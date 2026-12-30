import Foundation
import TestSupport
import Testing

@testable import ItemEditor

@MainActor
struct EditorPicturesTests {
    @Test func aPictureIsNotLookedForOnceThePageHasGone() async throws {
        let copy = Gate()
        defer { copy.open() }
        var isLooking = false
        let controller = EditorPageController(folder: try #require(ItemEditor.pageFolder), itemID: "item-1") { _ in
            isLooking = true
            defer { isLooking = false }
            await copy.wait()
            return nil
        }
        controller.show("![](a.png)\n")
        try await reach { isLooking }

        controller.teardown()

        #expect(await eventually { !isLooking })
    }
}
