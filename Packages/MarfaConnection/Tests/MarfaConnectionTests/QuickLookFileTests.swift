import Foundation
import Testing
import UniformTypeIdentifiers

@testable import MarfaConnection

struct QuickLookFileTests {
    private func scratch() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "ql-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func aTitleBecomesASafeNameWithTheRightEnding() {
        #expect(QuickLookFile.name(for: "a/b:c", type: .png) == "a-b-c.png")
        #expect(QuickLookFile.name(for: "photo.png", type: .png) == "photo.png")
        #expect(QuickLookFile.name(for: "..hidden", type: .data) == "hidden")
        #expect(QuickLookFile.name(for: "  ", type: .data) == "File")
        #expect(QuickLookFile.name(for: "notes", type: .data) == "notes")
    }

    @Test func aLongNameIsCutWithoutSplittingACharacter() {
        let title = String(repeating: "é", count: 300)
        let name = QuickLookFile.name(for: title, type: .pdf)
        #expect(name.utf8.count <= QuickLookFile.longestName)
        #expect(name.hasSuffix(".pdf"))
        #expect(String(name.dropLast(4)).allSatisfy { $0 == "é" })
    }

    @Test func aCopyIsMadeUnderTheItemsNameAndLeavesTheOriginalAlone() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appending(path: "hash1234", directoryHint: .notDirectory)
        try Data("bytes".utf8).write(to: original)

        let copy = try #require(
            await QuickLookFile.copy(of: original, titled: "Report", as: .plainText, in: root, process: 42))
        #expect(copy.url.lastPathComponent == "Report.txt")
        #expect(copy.url.path.contains("/42/"))
        #expect(try Data(contentsOf: copy.url) == Data("bytes".utf8))
        try Data("changed".utf8).write(to: copy.url)
        #expect(try Data(contentsOf: original) == Data("bytes".utf8))

        copy.remove()
        #expect(!FileManager.default.fileExists(atPath: copy.folder.path))
    }

    @Test func eachCopyHasAFolderOfItsOwn() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appending(path: "x", directoryHint: .notDirectory)
        try Data("1".utf8).write(to: original)
        let first = try #require(
            await QuickLookFile.copy(of: original, titled: "Item", as: .data, in: root, process: 1))
        let second = try #require(
            await QuickLookFile.copy(of: original, titled: "Item", as: .data, in: root, process: 1))
        #expect(first.folder != second.folder)

        first.remove()
        #expect(!FileManager.default.fileExists(atPath: first.url.path))
        #expect(try Data(contentsOf: second.url) == Data("1".utf8))
    }

    @Test func aMissingFileGivesNothingAndLeavesNoFolder() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let missing = root.appending(path: "nope", directoryHint: .notDirectory)
        let made = await QuickLookFile.copy(of: missing, titled: "x", as: .data, in: root, process: 7)
        #expect(made == nil)
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "7").path)) ?? []
        #expect(leftovers.isEmpty)
    }

    @Test func leftoversOfFinishedProcessesGoAndRunningOnesStay() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        for process in ["100", "200", "old-layout"] {
            let folder = root.appending(path: process, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        QuickLookFile.removeLeftovers(in: root) { $0 == 100 }
        let kept = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        #expect(kept == ["100"])
    }
}
