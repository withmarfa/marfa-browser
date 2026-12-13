import BrowserCore
import Foundation
import Synchronization
import TestSupport
import Testing

@testable import ItemEditor

/// Typing into a long body costs the same as typing into a short one, and drawing the editor reads no file.
@MainActor
struct EditorLongTextTests {
    /// A body of `characters` characters, with a multi-byte character in every line so the bytes are not the characters.
    private static func longBody(_ characters: Int = 1_000_000) -> String {
        let line = "A line of plain writing with an accent, caf\u{00E9}, and a second clause to follow it.\n"
        // Counting a string's characters reads it all, so the lines needed are worked out once, not counted each time.
        let text = String(repeating: line, count: characters / line.count + 1)
        return String(text.prefix(characters))
    }

    /// Counts the files a rescue reads.
    private final class Reads: Sendable {
        private let count = Mutex(0)
        var total: Int { count.withLock { $0 } }
        func counted() { count.withLock { $0 += 1 } }
    }

    private func countingRescue(_ scratch: Scratch, _ reads: Reads) -> TextRescue {
        TextRescue(directory: scratch.directory, onRead: { _ in reads.counted() })
    }

    /// The time of each `bodyEdited` call that types one more character at the end of `body`, the slowest first, and
    /// the text typed.
    private func timings(
        _ editor: EditorSession, after body: String, keystrokes: Int
    ) -> (times: [Duration], typed: String) {
        let clock = ContinuousClock()
        var text = body
        var times: [Duration] = []
        for index in 0..<keystrokes {
            text.append(index.isMultiple(of: 2) ? "x" : "\u{00E9}")
            let typed = text
            times.append(clock.measure { editor.bodyEdited(typed) })
        }
        return (times.sorted(by: >), text)
    }

    /// Typing at the end of a body of a million characters takes under this long per keystroke.
    ///
    /// One keystroke is one `bodyEdited` call. Before the comparisons were made cheap it took about 33 ms in a Debug
    /// build on an M4, and it takes about 0.3 ms now. The limit lies between the two, a third of the old cost
    /// and thirty times the new one. It is held only when `BROWSER_SPEED_LIMITS` is set, which CI does not.
    private static let keystrokeLimit = Duration.milliseconds(10)

    @Test func aKeystrokeInABodyOfAMillionCharactersIsQuick() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let body = Self.longBody()
        let editor = session(FakeDocument(item(body: body)), rescue: scratch.rescue)
        await editor.start()
        #expect(same(editor.body, body))

        let (slowest, typed) = timings(editor, after: body, keystrokes: 40)
        #expect(same(editor.body, typed))
        print("bodyEdited at \(body.count) characters: slowest of 40 keystrokes \(slowest[0]), median \(slowest[20])")
        expectWithinSpeedLimit(slowest[0], Self.keystrokeLimit, "The slowest keystroke took \(slowest[0]).")
    }

    @Test func drawingTheEditorWhileTypingIntoALongBodyIsQuick() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let body = Self.longBody()
        let editor = session(FakeDocument(item(body: body)), rescue: scratch.rescue)
        await editor.start()

        // What the editor view asks on each redraw, after each keystroke.
        let clock = ContinuousClock()
        var text = body
        var slowest = Duration.zero
        for _ in 0..<40 {
            text.append("x")
            editor.bodyEdited(text)
            slowest = max(slowest, clock.measure { _ = editor.hasTextNotKept })
        }
        print("hasTextNotKept at \(body.count) characters: slowest of 40 draws \(slowest)")
        expectWithinSpeedLimit(slowest, Self.keystrokeLimit)
        #expect(!editor.hasTextNotKept)
    }

    @Test func aKeystrokeReadsNoFileWhileOneTextIsFiled() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let reads = Reads()
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: countingRescue(scratch, reads))
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        // Text from a showing the session no longer remembers goes to a file of its own.
        editor.bodyEdited("Lost text", generation: page.generation + 99)
        #expect(scratch.texts == ["Lost text"])
        #expect(editor.hasTextNotKept)
        let before = reads.total

        for index in 0..<20 {
            editor.bodyEdited("Typed \(index)")
            #expect(editor.hasTextNotKept)
        }

        #expect(reads.total == before, "Typing and drawing read no rescue file.")
        // A flush still checks the file: it holds the filed text, so the flush names it.
        _ = await editor.flush(.body)
        #expect(reads.total > before, "A flush checks the file.")
    }

    @Test func aStaleRescueFileIsStillCaughtAtTheFlush() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let reads = Reads()
        let editor = session(FakeDocument(item(body: "Old")), rescue: countingRescue(scratch, reads))
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Lost text", generation: page.generation + 99)
        let file = try #require(scratch.files.first)
        try Data("Changed by someone".utf8).write(to: file)

        #expect(editor.hasTextNotKept)
        let named = editor.unkeptText.first { $0.text == "Lost text" }
        #expect(named?.file == nil, "The check that decides what the person is told reads the file.")
    }

    /// Text from the page arrives bridged from `NSString`; the session keeps it as its own bytes, so the comparisons
    /// each later step makes do not read the whole text again.
    @Test func bodyTextFromThePageIsKeptAsTheSessionsOwnBytes() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let editor = session(FakeDocument(item(body: "Start\n")), rescue: scratch.rescue)
        await editor.start()
        let typed = "Start, caf\u{00E9}\n"
        let units = Array(typed.utf16)
        let bridged = NSString(characters: units, length: units.count) as String
        #expect(bridged.utf8.withContiguousStorageIfAvailable { _ in true } == nil, "The test's text is bridged.")

        editor.bodyEdited(bridged)

        #expect(editor.body.utf8.withContiguousStorageIfAvailable { _ in true } == true)
        #expect(same(editor.body, typed))
    }

    @Test func textsAreSameOnlyByByte() {
        #expect(same("caf\u{00E9}", "caf\u{00E9}"))
        #expect(!same("caf\u{00E9}", "cafe\u{0301}"), "Composed differently is different text.")
        #expect(!same("abc", "abd"), "The same length, one byte apart.")
        #expect(!same("abc", "ab"))
        #expect(same("", ""))
        #expect(!same("", nil))
        #expect(same(nil, nil))
    }
}
