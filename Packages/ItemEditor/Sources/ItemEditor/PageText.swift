import Foundation

/// A change the page reports to the body: `removed` UTF-16 code units at `start` give way to `inserted`.
///
/// It turns the text the page last told the app of in showing `generation` into the report numbered `sequence`,
/// whose whole text is `length` UTF-16 code units long. The page counts in UTF-16, as JavaScript's strings do.
struct PageSplice: Equatable, Sendable {
    var generation: Int
    var sequence: Int
    var start: Int
    var removed: Int
    var inserted: String
    var length: Int
}

/// The body's text as the page last told the app of it, for each recent showing.
///
/// Each splice the page sends changes the text of its showing here, so typing in a long body never sends the whole
/// text. A splice that does not follow the last report, or that does not fit the text held, puts that showing in doubt:
/// the app asks the page for the whole text and takes no splice of that showing until it comes.
struct PageText {
    enum Applied: Equatable {
        /// The showing's text after the splice.
        case text(String)
        /// The splice is in a text the app already holds, or the showing waits for its whole text.
        case ignored
        /// The splice could not be applied: the page must send the showing's whole text.
        case askForWholeText
    }

    fileprivate struct Copy {
        var text: String
        /// The text's length in UTF-16 code units, which counting again would read the whole text.
        var length: Int
        /// A place in the text where the last change ended, as offsets in UTF-16 and UTF-8 code units.
        var mark = (utf16: 0, utf8: 0)
        /// The number of the report the text stands for: 0 for the text the showing loaded.
        var sequence = 0
        var inDoubt = false

        init(_ text: String, sequence: Int = 0) {
            var text = text
            text.makeContiguousUTF8()
            self.text = text
            self.length = text.utf16.count
            self.sequence = sequence
        }
    }

    /// As many showings as the session remembers.
    private static let kept = 8
    private var copies: [Int: Copy] = [:]

    /// The text of showing `generation` as the app holds it.
    func text(of generation: Int) -> String? {
        copies[generation]?.text
    }

    /// The number of the last report of showing `generation` the app applied, or `nil` while it waits for the whole
    /// text.
    func sequence(of generation: Int) -> Int? {
        guard let copy = copies[generation], !copy.inDoubt else { return nil }
        return copy.sequence
    }

    /// The page shows `text` as showing `generation`, and reports changes to it from now on.
    mutating func show(_ text: String, generation: Int) {
        copies[generation] = Copy(text)
        copies = copies.filter { $0.key > generation - Self.kept }
    }

    /// Takes the whole text of showing `generation` as report `sequence`, and says whether it is newer than the text
    /// held, or one the app waited for.
    mutating func take(_ text: String, generation: Int, sequence: Int) -> Bool {
        if let copy = copies[generation], sequence < copy.sequence || (sequence == copy.sequence && !copy.inDoubt) {
            return false
        }
        // A showing too old to remember is left to the session, which keeps its text in a file.
        guard copies[generation] != nil || generation > (copies.keys.max() ?? 0) - Self.kept else { return true }
        copies[generation] = Copy(text, sequence: sequence)
        return true
    }

    /// Waits for the whole text of showing `generation`, and says whether the page must be asked for it.
    mutating func doubt(_ generation: Int) -> Bool {
        guard copies[generation]?.inDoubt != true else { return false }
        if copies[generation] == nil {
            copies[generation] = Copy("")
            copies[generation]?.sequence = -1
        }
        copies[generation]?.inDoubt = true
        return true
    }

    mutating func apply(_ splice: PageSplice) -> Applied {
        guard var copy = copies[splice.generation] else {
            return doubt(splice.generation) ? .askForWholeText : .ignored
        }
        if copy.inDoubt || splice.sequence <= copy.sequence { return .ignored }
        guard splice.sequence == copy.sequence + 1, copy.apply(splice) else {
            return doubt(splice.generation) ? .askForWholeText : .ignored
        }
        copies[splice.generation] = copy
        return .text(copy.text)
    }
}

extension PageText.Copy {
    /// Applies `splice` to the text, or changes nothing and says so when it does not fit.
    ///
    /// The cost is the bytes copied and the code units walked from the nearest of the start, the end and the place
    /// the last change ended, so typing in a long text stays quick.
    fileprivate mutating func apply(_ splice: PageSplice) -> Bool {
        let inserted = splice.inserted.utf16.count
        guard splice.start >= 0, splice.removed >= 0, splice.start <= length, splice.removed <= length - splice.start,
            length - splice.removed + inserted == splice.length,
            let lower = index(at: splice.start),
            let upper = text.utf16.index(lower, offsetBy: splice.removed, limitedBy: text.utf16.endIndex),
            upper.samePosition(in: text.unicodeScalars) != nil
        else { return false }
        let utf8 = text.utf8
        let lower8 = utf8.distance(from: utf8.startIndex, to: lower)
        let upper8 = utf8.distance(from: utf8.startIndex, to: upper)
        var added = splice.inserted
        let addedBytes = added.utf8.count
        text = text.withUTF8 { old in
            added.withUTF8 { new in
                String(unsafeUninitializedCapacity: old.count - (upper8 - lower8) + new.count) { buffer in
                    var written = 0
                    for part in [
                        UnsafeBufferPointer(rebasing: old[..<lower8]), new,
                        UnsafeBufferPointer(rebasing: old[upper8...]),
                    ] {
                        if let base = part.baseAddress, let target = buffer.baseAddress {
                            UnsafeMutableRawPointer(target + written).copyMemory(from: base, byteCount: part.count)
                        }
                        written += part.count
                    }
                    return written
                }
            }
        }
        length = splice.length
        mark = (splice.start + inserted, lower8 + addedBytes)
        sequence = splice.sequence
        return true
    }

    /// The index at `offset` UTF-16 code units, or `nil` when that falls inside a character's surrogate pair.
    private func index(at offset: Int) -> String.Index? {
        let utf16 = text.utf16
        let marked = text.utf8.index(text.utf8.startIndex, offsetBy: mark.utf8)
        let from =
            [(0, utf16.startIndex), (mark.utf16, marked), (length, utf16.endIndex)]
            .min { abs($0.0 - offset) < abs($1.0 - offset) } ?? (0, utf16.startIndex)
        let distance = offset - from.0
        guard
            let index = utf16.index(
                from.1, offsetBy: distance, limitedBy: distance < 0 ? utf16.startIndex : utf16.endIndex),
            index.samePosition(in: text.unicodeScalars) != nil
        else { return nil }
        return index
    }
}
