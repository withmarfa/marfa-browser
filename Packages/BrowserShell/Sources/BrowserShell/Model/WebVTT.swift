import Foundation

/// One line of a transcript: what is said and the time it starts and ends, in seconds.
struct TranscriptCue: Equatable, Identifiable, Sendable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
}

/// Reads the cues of a WebVTT file, the form a transcript is kept in.
enum WebVTT {
    /// The most bytes of a transcript the page reads.
    static let mostBytes = 8 * 1024 * 1024

    /// The cues of `text` in the order the file gives them.
    ///
    /// A leading byte order mark, any line ending, cue settings after the times, an identifier line before the times, a
    /// cue of several lines and hours left out of a time are all read. Notes, styles, regions, markup inside a cue and a
    /// cue with no times or no words are left out.
    static func cues(in text: String) -> [TranscriptCue] {
        let lines = text.drop { $0 == "\u{FEFF}" }.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var cues: [TranscriptCue] = []
        var block: [Substring] = []
        var isFirstBlock = true

        func finish() {
            defer { block.removeAll(keepingCapacity: true) }
            if isFirstBlock {
                isFirstBlock = false
                if block.first?.hasPrefix("WEBVTT") == true { return }
            }
            guard let timing = block.firstIndex(where: { $0.contains("-->") }) else { return }
            guard let times = Self.times(in: block[timing]) else { return }
            let words = block[(timing + 1)...].map { Self.plain($0) }.filter { !$0.isEmpty }
            guard !words.isEmpty else { return }
            cues.append(
                TranscriptCue(id: cues.count, start: times.start, end: times.end, text: words.joined(separator: "\n")))
        }

        for line in lines {
            if line.allSatisfy({ $0 == " " || $0 == "\t" }) {
                finish()
            } else {
                block.append(line)
            }
        }
        finish()
        return cues
    }

    /// The cue being said at `time`, or `nil` between cues and outside them.
    ///
    /// Where cues overlap, it is the one that started last.
    static func current(in cues: [TranscriptCue], at time: Double) -> Int? {
        cues.lastIndex { $0.start <= time && time < $0.end }
    }

    /// A time as `mm:ss.ttt` or `hh:mm:ss.ttt`, in seconds; a comma may stand for the point.
    static func seconds(_ text: Substring) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let seconds = parts[parts.count - 1].replacing(",", with: ".")
        guard let value = Double(seconds), value >= 0, value.isFinite,
            parts[..<(parts.count - 1)].allSatisfy({ part in
                !part.isEmpty && part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber)
            }),
            let minutes = Double(parts[parts.count - 2]), minutes.isFinite
        else { return nil }
        let hours = parts.count == 3 ? Double(parts[0]) ?? 0 : 0
        return hours * 3600 + minutes * 60 + value
    }

    private static func times(in line: Substring) -> (start: Double, end: Double)? {
        guard let arrow = line.range(of: "-->") else { return nil }
        let start = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
        let rest = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
        let end = rest.prefix { $0 != " " && $0 != "\t" }
        guard let from = seconds(Substring(start)), let to = seconds(end) else { return nil }
        return (from, to)
    }

    /// A cue's line without its markup, with the character references a cue may hold decoded.
    private static func plain(_ line: Substring) -> String {
        var result = ""
        var inTag = false
        for character in line {
            switch character {
            case "<": inTag = true
            case ">" where inTag: inTag = false
            default: if !inTag { result.append(character) }
            }
        }
        for (reference, character) in references {
            result = result.replacing(reference, with: character)
        }
        return result.replacing("&amp;", with: "&").trimmingCharacters(in: .whitespaces)
    }

    private static let references = [
        ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", "\u{00A0}"), ("&lrm;", "\u{200E}"), ("&rlm;", "\u{200F}"),
    ]
}
