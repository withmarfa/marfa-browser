import Foundation
import Testing

@testable import BrowserShell

/// Save a Copy puts the file's bytes where the person chose, unchanged, over a file of the same name, and readable as a
/// newly saved file is, though the temporary copy only its owner could read.
struct FilePlacingTests {
    @Test func aSavedCopyKeepsEveryByteAndReplacesAFileOfTheSameName() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let bytes = Data((0..<1_000_000).map { _ in UInt8.random(in: .min ... .max) })

        let first = folder.appending(path: "first")
        try bytes.write(to: first)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: first.path)
        let saved = folder.appending(path: "Scan: 1.pdf")
        try await FilePlacing.place(first, at: saved)
        #expect(try Data(contentsOf: saved) == bytes)
        #expect(try manager.attributesOfItem(atPath: saved.path)[.posixPermissions] as? Int == 0o644)

        let second = folder.appending(path: "second")
        try Data(bytes.reversed()).write(to: second)
        try await FilePlacing.place(second, at: saved)
        #expect(try Data(contentsOf: saved) == Data(bytes.reversed()))
        #expect(try manager.contentsOfDirectory(atPath: folder.path) == ["Scan: 1.pdf"])
    }
}
