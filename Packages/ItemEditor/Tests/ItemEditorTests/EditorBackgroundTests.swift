import AppKit
import Testing
import WebKit

@testable import ItemEditor

/// The item's text sits on the page's sheet, in light and dark: the web view draws no ground of its own.
@MainActor
struct EditorBackgroundTests {
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func theSheetShowsBehindTheText(appearance: NSAppearance.Name) async throws {
        let folder = try #require(ItemEditor.pageFolder)
        let controller = EditorPageController(folder: folder, itemID: "item-1", flushLimit: .seconds(60))
        defer { controller.teardown() }
        let web = controller.webView
        web.appearance = NSAppearance(named: appearance)
        // The controller skips a setter WebKit no longer offers, so this is what notices.
        try #require(
            web.responds(to: NSSelectorFromString("_setDrawsBackground:")),
            "WebKit no longer offers _setDrawsBackground:")
        #expect(web.value(forKey: "drawsBackground") as? Bool == false)
        #expect(web.underPageBackgroundColor.alphaComponent == 0)

        web.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        controller.show("Some text")
        #expect(await controller.handOver() == .nothing)
        let picture = try await web.takeSnapshot(configuration: nil)
        let bitmap = try #require(
            picture.cgImage(forProposedRect: nil, context: nil, hints: nil).map(NSBitmapImageRep.init(cgImage:)))
        let corner = try #require(bitmap.colorAt(x: bitmap.pixelsWide - 2, y: bitmap.pixelsHigh - 2))
        #expect(corner.alphaComponent == 0, "The page draws nothing where it has no text: \(corner)")
    }
}
