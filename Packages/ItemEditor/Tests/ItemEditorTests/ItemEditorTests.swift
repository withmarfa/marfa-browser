import Foundation
import Testing

@testable import ItemEditor

struct ItemEditorTests {
    @Test func theEditorPageIsPartOfThePackage() throws {
        let folder = try #require(ItemEditor.pageFolder)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "index.html").path))
    }
}
