import BrowserCore
import Foundation
import ImageIO
import Synchronization
import TestSupport
import Testing
import UniformTypeIdentifiers

@testable import MarfaConnection

/// Making a card's picture of a file on this Mac, and keeping the pictures made.
struct CardPictureMakerTests {
    private func scratch() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "card-pictures-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func aPictureKeptUnderAKeyIsReadBackOnlyUnderThatKey() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let maker = CardPictureMaker(folder: root)
        let place = try #require(CardPlace(latitude: 38.7, longitude: -9.1))
        let size = CGSize(width: 176, height: 108)
        let light = CardPictureMaker.mapKey(place, size: size, scale: 2, dark: false)

        await maker.keep(Data("map".utf8), as: light)
        #expect(await maker.kept(light) == Data("map".utf8))
        #expect(await maker.kept(CardPictureMaker.mapKey(place, size: size, scale: 2, dark: true)) == nil)
        #expect(await maker.kept(CardPictureMaker.mapKey(place, size: size, scale: 1, dark: false)) == nil)
        #expect(await CardPictureMaker(folder: nil).kept(light) == nil)
    }

    @Test func theKeptPicturesAreTrimmedWheneverTheyPassTheLimitNotOnlyOnce() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let maker = CardPictureMaker(folder: root, limit: 1_000)
        for index in 0..<10 {
            await maker.keep(Data(repeating: UInt8(index), count: 300), as: "picture \(index)")
            let sizes = try FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.fileSizeKey]
            )
            .map { try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
            #expect(sizes.reduce(0, +) <= 1_000, "after keeping picture \(index)")
        }
        #expect(await maker.kept("picture 9") != nil)
        #expect(await maker.kept("picture 0") == nil)
    }

    @Test func quickLookDrawsTheFirstPageOfATextFile() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "notes", directoryHint: .notDirectory)
        try Data("Shall we book the tram tour for Saturday?\n".utf8).write(to: file)

        let bytes = try #require(
            await CardPictureMaker.preview(of: file, type: .plainText, size: CGSize(width: 120, height: 160), scale: 2))
        let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.heic.identifier)
        #expect(CGImageSourceGetCount(source) == 1)
    }

    /// Work that, like a cancelled `MKMapSnapshotter`, never answers once it is stopped.
    private final class SilentWork: Sendable {
        let answer = Mutex<(@Sendable (Int?) -> Void)?>(nil)
        let stopped = Mutex(false)

        var started: Bool { answer.withLock { $0 != nil } }

        func start(_ answer: @escaping @Sendable (Int?) -> Void) { self.answer.withLock { $0 = answer } }
        func stop() { stopped.withLock { $0 = true } }
    }

    @MainActor @Test(.timeLimit(.minutes(1))) func aCancelledReadEndsThoughTheWorkNeverAnswersOnceStopped() async throws
    {
        let work = SilentWork()
        let ended = Mutex(false)
        let read = Task {
            let answer = await CardPictureMaker.firstAnswer(work.start, stop: work.stop)
            ended.withLock { $0 = true }
            return answer
        }
        try await reach { work.started }
        read.cancel()
        try await reach { ended.withLock { $0 } }
        #expect(await read.value == nil)
        #expect(work.stopped.withLock { $0 })
        // An answer after the cancel is dropped, not handed to a task that has moved on.
        work.answer.withLock { $0 }?(7)
    }

    @MainActor @Test(.timeLimit(.minutes(1))) func aReadCancelledBeforeItBeginsStartsNoWork() async {
        let work = SilentWork()
        let read = Task { await CardPictureMaker.firstAnswer(work.start, stop: work.stop) }
        read.cancel()
        #expect(await read.value == nil)
        #expect(!work.started)
    }

    @MainActor @Test func theWorksFirstAnswerIsTheOneRead() async throws {
        let work = SilentWork()
        let read = Task { await CardPictureMaker.firstAnswer(work.start, stop: work.stop) }
        try await reach { work.started }
        work.answer.withLock { $0 }?(7)
        work.answer.withLock { $0 }?(8)
        #expect(await read.value == 7)
        read.cancel()
    }
}
