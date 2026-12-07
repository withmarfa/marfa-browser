import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

/// A file source that counts its calls and holds each answer until the test lets it go.
@MainActor
private final class CountingFiles: ItemFileAccess {
    private(set) var calls = 0
    private(set) var inFlight = 0
    private(set) var mostInFlight = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    let copy: URL?
    let holds: Bool

    init(copy: URL?, holds: Bool) {
        self.copy = copy
        self.holds = holds
    }

    func fileCopy(of itemID: String) async throws -> URL? {
        calls += 1
        inFlight += 1
        mostInFlight = max(mostInFlight, inFlight)
        if holds { await withCheckedContinuation { held.append($0) } }
        inFlight -= 1
        return copy
    }

    var heldCount: Int { held.count }

    func releaseOne() {
        if !held.isEmpty { held.removeFirst().resume() }
    }
}

@MainActor
struct CardPicturesTests {
    private func row(_ id: String) -> ItemRow { .make(id, type: "core.picture") }

    private func notAPicture() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "card-\(UUID().uuidString).png")
        try Data("not a picture".utf8).write(to: url)
        return url
    }

    private func settle(until done: () -> Bool) async {
        for _ in 0..<500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aCardThatLeavesBeforeItSettlesReadsNothing() async {
        let files = CountingFiles(copy: nil, holds: false)
        let pictures = CardPictures(settle: .milliseconds(150))
        let task = Task { await pictures.picture(for: row("a"), from: files) }
        task.cancel()
        #expect(await task.value == nil)
        #expect(files.calls == 0)
    }

    @Test func atMostFourPicturesAreReadAtOnce() async throws {
        let files = CountingFiles(copy: nil, holds: true)
        let pictures = CardPictures(settle: .zero, limit: 4)
        let tasks = (0..<8).map { n in Task { await pictures.picture(for: row("p\(n)"), from: files) } }
        await settle { files.heldCount == 4 }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(files.calls == 4)
        for _ in 0..<8 {
            files.releaseOne()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
        for task in tasks { _ = await task.value }
        #expect(files.calls == 8)
        #expect(files.mostInFlight == 4)
    }

    @Test func aCardCancelledWhileWaitingForAPlaceNeverReads() async {
        let files = CountingFiles(copy: nil, holds: true)
        let pictures = CardPictures(settle: .zero, limit: 1)
        let first = Task { await pictures.picture(for: row("a"), from: files) }
        await settle { files.heldCount == 1 }
        let second = Task { await pictures.picture(for: row("b"), from: files) }
        try? await Task.sleep(for: .milliseconds(50))
        second.cancel()
        #expect(await second.value == nil)
        files.releaseOne()
        _ = await first.value
        #expect(files.calls == 1)
    }

    @Test func aBrokenFileIsNotReadAgain() async throws {
        let url = try notAPicture()
        defer { try? FileManager.default.removeItem(at: url) }
        let files = CountingFiles(copy: url, holds: false)
        let pictures = CardPictures(settle: .zero)
        #expect(await pictures.picture(for: row("a"), from: files) == nil)
        #expect(await pictures.picture(for: row("a"), from: files) == nil)
        #expect(files.calls == 1)
    }
}
