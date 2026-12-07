import Foundation

/// One line of a transcript: what is said and the time it starts and ends, in seconds.
struct TranscriptCue: Equatable, Identifiable, Sendable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
    /// The latest end among this cue and the cues before it, which ``WebVTT/current(in:at:)`` uses to know when to stop
    /// looking back. ``WebVTT/cues(in:)`` sets it; a cue made by hand holds its own end.
    let reach: Double

    init(id: Int, start: Double, end: Double, text: String, reach: Double? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.reach = reach ?? end
    }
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
        return Self.withReach(Self.inOrder(cues))
    }

    /// The cues with each one's ``TranscriptCue/reach``.
    private static func withReach(_ cues: [TranscriptCue]) -> [TranscriptCue] {
        var latest = -Double.infinity
        return cues.map { cue in
            latest = max(latest, cue.end)
            return TranscriptCue(id: cue.id, start: cue.start, end: cue.end, text: cue.text, reach: latest)
        }
    }

    /// The cues by start time, so ``current(in:at:)`` can search them.
    ///
    /// A file nearly always gives them that way.
    private static func inOrder(_ cues: [TranscriptCue]) -> [TranscriptCue] {
        guard !zip(cues, cues.dropFirst()).allSatisfy({ $0.start <= $1.start }) else { return cues }
        let sorted = cues.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
        return sorted.enumerated().map { index, entry in
            TranscriptCue(id: index, start: entry.element.start, end: entry.element.end, text: entry.element.text)
        }
    }

    /// The cue being said at `time`, or `nil` between cues and outside them.
    ///
    /// `cues` are by start time, as ``cues(in:)`` gives them. Where cues overlap, it is the one that started last and
    /// has not ended. It looks back only while an earlier cue could still be running.
    static func current(in cues: [TranscriptCue], at time: Double) -> Int? {
        var low = 0
        var high = cues.count
        while low < high {
            let middle = (low + high) / 2
            if cues[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        var index = low - 1
        while index >= 0, cues[index].reach > time {
            if time < cues[index].end { return index }
            index -= 1
        }
        return nil
    }

    /// A time as `mm:ss.ttt` or `hh:mm:ss.ttt`, in seconds; a comma may stand for the point.
    ///
    /// Every part is ASCII digits, and the seconds may carry one point and its digits, so `1e3`, `inf` and a sign are
    /// not times.
    static func seconds(_ text: Substring) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let fields = parts[parts.count - 1].split(
            omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "," })
        guard fields.count <= 2, fields.allSatisfy({ isDigits($0) }) else { return nil }
        let whole = Double(fields[0]) ?? 0
        let fraction = fields.count == 2 ? Double("0." + fields[1]) ?? 0 : 0
        let clock = parts[..<(parts.count - 1)]
        guard clock.allSatisfy({ isDigits($0) }), let minutes = Double(parts[parts.count - 2]) else { return nil }
        let hours = parts.count == 3 ? Double(parts[0]) ?? 0 : 0
        let total = hours * 3600 + minutes * 60 + whole + fraction
        return total.isFinite ? total : nil
    }

    private static func isDigits(_ text: Substring) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber }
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
    ///
    /// A `<` opens markup only when a letter, `/` or digit follows it and a `>` follows later; otherwise it is the
    /// character itself, as in `a < b`.
    private static func plain(_ line: Substring) -> String {
        var result = ""
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == "<", let close = tagEnd(in: line, from: index) {
                index = line.index(after: close)
                continue
            }
            result.append(character)
            index = line.index(after: index)
        }
        for (reference, character) in references {
            result = result.replacing(reference, with: character)
        }
        return result.replacing("&amp;", with: "&").trimmingCharacters(in: .whitespaces)
    }

    /// Where the tag that starts at `open` ends, or `nil` where what follows `<` is not markup.
    private static func tagEnd(in line: Substring, from open: Substring.Index) -> Substring.Index? {
        let next = line.index(after: open)
        guard next < line.endIndex else { return nil }
        let first = line[next]
        guard first.isLetter || first.isNumber || first == "/" else { return nil }
        return line[next...].firstIndex(of: ">")
    }

    private static let references = [
        ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", "\u{00A0}"), ("&lrm;", "\u{200E}"), ("&rlm;", "\u{200F}"),
    ]
}
