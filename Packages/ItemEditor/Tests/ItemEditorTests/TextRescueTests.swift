import Foundation
import Testing

@testable import ItemEditor

struct TextRescueTests {
    private static let noon = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func textKeptComesBackByteForByte() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let text = "a  \r\nb\u{0301}\t\n"
        let place = try #require(scratch.rescue.keep(text, title: "Plan", label: "Text"))
        #expect(try Data(contentsOf: place) == Data(text.utf8))
        #expect(scratch.rescue.holds(place, exactly: text))
        #expect(!scratch.rescue.holds(place, exactly: "a  \r\nb\u{0301}\t"))
        #expect(!scratch.rescue.holds(place, exactly: "a  \r\n\u{00E9}\t\n"), "Composed differently is different text.")
    }

    @Test func everyRescueIsANewFileNamedForTheItemAndTheTime() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let first = try #require(scratch.rescue.keep("first", title: "Plan", label: "Text", at: Self.noon))
        let second = try #require(scratch.rescue.keep("second", title: "Plan", label: "Text", at: Self.noon))

        #expect(first != second)
        #expect(scratch.texts == ["first", "second"], "A rescue never replaces another.")
        #expect(first.lastPathComponent.hasPrefix("Plan (Text) "))
        #expect(first.pathExtension == "md")
        #expect(first.deletingLastPathComponent().standardizedFileURL == scratch.directory.standardizedFileURL)

        #expect(scratch.rescue.release(first, holding: "first"))
        #expect(scratch.texts == ["second"])
        #expect(!scratch.rescue.release(first, holding: "first"))
    }

    @Test func releaseRemovesOnlyAFileThatHoldsWhatWasWritten() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let changed = try #require(scratch.rescue.keep("written", title: "Plan", label: "Text"))
        try Data("written, and changed".utf8).write(to: changed)
        let composed = try #require(scratch.rescue.keep("caf\u{00E9}", title: "Plan", label: "Text"))

        #expect(!scratch.rescue.release(changed, holding: "written"))
        #expect(!scratch.rescue.release(composed, holding: "cafe\u{0301}"), "Composed differently is different text.")
        #expect(scratch.texts == ["caf\u{00E9}", "written, and changed"])
    }

    @Test func theFolderAndItsFilesAreTheOwnersAlone() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let place = try #require(scratch.rescue.keep("private", title: "Plan", label: "Text"))
        let file = try FileManager.default.attributesOfItem(atPath: place.path)
        let folder = try FileManager.default.attributesOfItem(atPath: scratch.directory.path)
        #expect((file[.posixPermissions] as? Int) == 0o600)
        #expect((folder[.posixPermissions] as? Int) == 0o700)
    }

    @Test func aTitleNamedLikeAPathStaysInsideTheFolder() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let place = try #require(scratch.rescue.keep("x", title: "../escape/ item:1\n", label: "Text"))
        #expect(place.deletingLastPathComponent().standardizedFileURL == scratch.directory.standardizedFileURL)
        #expect(!place.lastPathComponent.hasPrefix("."))
    }

    @Test func anItemWithNoTitleIsUntitled() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let place = try #require(scratch.rescue.keep("x", title: "  ", label: "Text"))
        #expect(place.lastPathComponent.hasPrefix("Untitled (Text) "))
    }

    @Test func releaseRemovesOnlyAFileInsideTheFolder() throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        _ = try #require(scratch.rescue.keep("inside", title: "Plan", label: "Text"))
        let outside = FileManager.default.temporaryDirectory.appending(path: "ItemEditorTests \(UUID().uuidString).md")
        try Data("outside".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        #expect(!scratch.rescue.release(outside, holding: "outside"))

        #expect(FileManager.default.fileExists(atPath: outside.path))
    }

    @Test func aRescueThatCannotWriteSaysSo() {
        let scratch = Scratch()
        defer { scratch.remove() }
        #expect(scratch.blocked.keep("x", title: "Plan", label: "Text") == nil)
    }
}
