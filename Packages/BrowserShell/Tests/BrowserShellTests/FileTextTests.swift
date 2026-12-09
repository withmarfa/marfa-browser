import Foundation
import Testing

@testable import BrowserShell

struct FileTextTests {
    private func file(_ bytes: [UInt8]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "file-text-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "File.txt")
        try Data(bytes).write(to: url)
        return url
    }

    @Test func textIsReadAsItIs() throws {
        let url = try file(Array("a,b\r\n“é”\n".utf8))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(FileText.text(at: url) == "a,b\r\n“é”\n")
    }

    @Test func aByteOrderMarkIsNotShown() throws {
        let url = try file([0xEF, 0xBB, 0xBF] + Array("hi".utf8))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(FileText.text(at: url) == "hi")
    }

    @Test func aFileOverTheCapIsNotShownAsText() throws {
        let url = try file(Array(repeating: UInt8(ascii: "a"), count: 11))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(FileText.text(at: url, cap: 10) == nil)
        #expect(FileText.text(at: url, cap: 11)?.count == 11)
    }

    @Test(arguments: [[UInt8(0xFF), 0xFE, 0x41], [UInt8(0x61), 0x00, 0x62]])
    func bytesThatAreNotTextAreNotShownAsText(bytes: [UInt8]) throws {
        let url = try file(bytes)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(FileText.text(at: url) == nil)
    }

    @Test func aMissingFileIsNotShownAsText() {
        #expect(FileText.text(at: URL(filePath: "/tmp/no-such-\(UUID().uuidString).txt")) == nil)
    }

    @Test func aDescriptionNamesTheTypeAndTheSize() throws {
        let url = try file(Array(repeating: UInt8(ascii: "a"), count: 2000))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let words = FileDescription.of(url)
        #expect(words.localizedCaseInsensitiveContains("text"))
        #expect(words.localizedCaseInsensitiveContains("kB"))
    }
}
