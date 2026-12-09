import AppKit
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct PictureLoadingTests {
    private final class Reads: @unchecked Sendable {
        private let lock = NSLock()
        private var made = 0
        var count: Int { lock.withLock { made } }
        func add() { lock.withLock { made += 1 } }
    }

    private let url = URL(fileURLWithPath: "/x/Large.png")

    private func model(reads: Reads, succeeding: Bool = true) -> PictureLoading {
        PictureLoading(settle: .milliseconds(50)) { [url] _, side in
            reads.add()
            guard succeeding else { return nil }
            return DecodedPicture(
                url: url, image: NSImage(), naturalSize: CGSize(width: 6000, height: 4000), fullSide: 6000,
                decodedSide: side ?? 6000)
        }
    }

    @Test func aWindowBeingResizedStartsOneDecode() async {
        let reads = Reads()
        let loading = model(reads: reads)
        await loading.load(url: url, viewport: CGSize(width: 300, height: 200), scale: 1, zoom: nil)
        #expect(reads.count == 1)
        var task: Task<Void, Never>?
        for width in [600, 900, 1300, 1700, 2100] {
            task?.cancel()
            let room = CGSize(width: width, height: 500)
            task = Task { await loading.load(url: url, viewport: room, scale: 1, zoom: nil) }
            await Task.yield()
        }
        await task?.value
        #expect(reads.count == 2)
        #expect(loading.picture?.decodedSide == 2304)
    }

    @Test func aFileThatCannotBeReadIsReadOnceUntilItChanges() async {
        let reads = Reads()
        let loading = model(reads: reads, succeeding: false)
        for width in [300, 700, 1100, 1500] {
            await loading.load(url: url, viewport: CGSize(width: width, height: 500), scale: 1, zoom: nil)
        }
        #expect(reads.count == 1)
        #expect(loading.failed)
        let other = URL(fileURLWithPath: "/x/Other.png")
        await loading.load(url: other, viewport: CGSize(width: 300, height: 500), scale: 1, zoom: nil)
        #expect(reads.count == 2)
    }
}
