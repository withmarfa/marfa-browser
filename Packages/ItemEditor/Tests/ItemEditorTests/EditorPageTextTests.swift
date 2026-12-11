import BrowserCore
import Foundation
import TestSupport
import Testing
import WebKit

@testable import ItemEditor

/// Runs the real page in a web view that is never shown, and holds the body's text the app builds from the page's
/// reports to the text the page shows.
@MainActor
struct EditorPageTextTests {
    /// Random edits meet every place a change could be measured wrong: composed and decomposed characters, a combining
    /// mark on its own, surrogate pairs that share their first half, CRLF, undo, a whole text replaced, two edits in
    /// one report, saves while reports are on their way, a page that shows the text again or loads again meanwhile,
    /// and reports the app cannot apply.
    @Test(.timeLimit(.minutes(5)))
    func theBodyTheAppHoldsIsThePagesByteForByteAfterAnyEdits() async throws {
        let seed = UInt64.random(in: 0...UInt64.max)
        var random = SplitMix64(seed: seed)
        let scratch = Scratch()
        defer { scratch.remove() }
        let start = "# Caf\u{E9} cafe\u{301}\r\n\r\n- 😀 one\r\n- 👍🏽 two\n\nLast line\r\n"
        let document = FakeDocument(item(body: start))
        let editor = EditorSession(
            document: document, unsavedText: nil, rescue: scratch.rescue, saveDelay: .milliseconds(1))
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(60))
        defer { controller.teardown() }
        controller.handlers.changed = { editor.bodyEdited($0, generation: $1) }
        // Each report the page did not make asks it for the whole text at most once, and each it made applies.
        var notSent = 0
        var askedForWholeText = 0
        controller.onPageCall = { if $0 == .resendText { askedForWholeText += 1 } }
        await editor.start()
        editor.attach(controller)
        #expect(await controller.loaded(timeout: .seconds(120)) == .nothing)

        @discardableResult func run(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
            try await controller.webView.callAsyncJavaScript(
                script, arguments: arguments, in: nil, contentWorld: .page)
        }
        // The text the page was given in the showing it shows, which it answers `null` for.
        var shown = start
        func pageText() async -> String? {
            guard let answer = try? await run("return window.editor.markdown()") else { return nil }
            return answer as? String ?? shown
        }

        for round in 0..<80 {
            let context = "Seed \(seed), round \(round)."
            let generation = controller.generation

            // The app holds the page's text and its last report here, so a report it did not send is one the app
            // cannot apply.
            if random.next() % 5 == 0, let sequence = controller.pageText.sequence(of: generation) {
                notSent += 1
                try await run(
                    Self.reportTheAppCannotApply,
                    ["kind": Int(random.next() % 5), "generation": generation, "sequence": sequence, "shown": shown])
            }

            let typed = try #require(
                try await run(
                    Self.edits,
                    ["seed": Int(random.next() % (1 << 32)), "generation": generation, "shown": shown]) as? String)

            switch random.next() % 12 {
            case 0:
                // The session shows its text again while the page's reports of the old showing are on their way.
                editor.attach(controller)
                shown = editor.body
                #expect(
                    await eventually { sameBytes(controller.pageText.text(of: generation), typed) },
                    "The app holds the replaced showing's last text. \(context)")
            case 1:
                // The page loads again, from the text the app holds.
                controller.processEnded()
                #expect(await eventually(timeout: .seconds(60)) { controller.showsText }, "\(context)")
                shown = try #require(controller.pageText.text(of: controller.generation))
            case 2:
                // A late report kept as a copy sends typing after it to a file, so the flush saves it there.
                let outcome = await editor.flush(.body)
                let kept =
                    sameBytes(document.current?.body, typed)
                    || editor.unkeptText.contains { $0.source == .part(.body) && sameBytes($0.text, typed) }
                #expect(kept, "A flush keeps the page's text (\(outcome)). \(context)")
            default:
                break
            }

            // Every report builds on the last, so the walk stops at the first difference.
            try #require(
                await eventuallyAsking {
                    guard let text = await pageText() else { return false }
                    return sameBytes(editor.body, text)
                }, "The session holds the page's text. \(context)")
            let text = await pageText()
            switch await controller.handOver() {
            case .nothing:
                break
            case .text(let handed):
                #expect(sameBytes(handed.markdown, text), "\(context)")
                #expect(await controller.handOver() == .nothing, "The app holds the page's last report. \(context)")
            case .failed(let reason):
                Issue.record("The hand-over failed: \(reason). \(context)")
            }
        }
        #expect(askedForWholeText <= notSent, "Every report the page made applied. Seed \(seed).")
    }

    /// Makes one to three edits at once, so the page reports them together, and answers the text after them.
    private static let edits = """
        let state = seed >>> 0
        const random = () => {
          state = (state + 0x6d2b79f5) >>> 0
          let t = Math.imul(state ^ (state >>> 15), state | 1)
          t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
          return ((t ^ (t >>> 14)) >>> 0) / 4294967296
        }
        const pick = (list) => list[Math.floor(random() * list.length)]
        const pieces = ['a', '\\u00e9', 'e\\u0301', '\\u0301', '😀', '😁', '🙂', '👍🏽', '\\r\\n', '\\n', ' ', '#', '- ', '**']
        const words = (most) => {
          let text = ''
          for (let n = Math.floor(random() * (most + 1)); n > 0; n--) text += pick(pieces)
          return text
        }
        const text = () => window.editor.markdown() ?? shown
        const edit = () => {
          const now = text()
          const bounds = [0]
          for (const point of now) bounds.push(bounds[bounds.length - 1] + point.length)
          const from = Math.floor(random() * bounds.length)
          const to = Math.min(bounds.length - 1, from + Math.floor(random() * 4))
          return now.slice(0, bounds[from]) + words(3) + now.slice(bounds[to])
        }
        for (let steps = 1 + Math.floor(random() * 3); steps > 0; steps--) {
          const roll = random()
          if (roll < 0.15) window.editor.undo(generation)
          else if (roll < 0.2) window.editor.replaceSource(words(60), generation)
          else window.editor.replaceSource(edit(), generation)
        }
        return text()
        """

    /// Posts a report the page did not make, as the next one the app waits for: one past it, one outside the text,
    /// one whose length does not add up, one inside a surrogate pair, and one with fields missing.
    private static let reportTheAppCannotApply = """
        const now = window.editor.markdown() ?? shown
        const report = { type: 'spliced', generation, sequence: sequence + 1, start: 0, removed: 0, inserted: 'x' }
        const inPair = [...now.matchAll(/[\\udc00-\\udfff]/g)].map((match) => match.index)[0]
        switch (kind) {
          case 0:
            Object.assign(report, { sequence: sequence + 2, length: now.length + 1 })
            break
          case 1:
            Object.assign(report, { start: now.length + 1, inserted: '', length: now.length })
            break
          case 2:
            Object.assign(report, { length: now.length })
            break
          case 3:
            Object.assign(report, { start: inPair ?? now.length + 1, length: now.length + 1 })
            break
          default:
            delete report.inserted
        }
        window.webkit.messageHandlers.host.postMessage(report)
        """

    /// The walk above never delivers an older whole text, so a refusal of one needs a test of its own.
    @Test
    func anOlderWholeTextIsRefused() {
        var text = PageText()
        text.show("start", generation: 1)
        let newer = text.take("newer", generation: 1, sequence: 3)
        let older = text.take("older", generation: 1, sequence: 2)
        #expect(newer)
        #expect(!older)
    }
}

/// A seeded generator, so a failing walk can be run again from the seed its expectations name.
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE5_E4B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
