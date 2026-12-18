import AppKit
import SwiftUI
import TestSupport
import Testing

@testable import BrowserDesign

/// A card's face drawn on a mat with no room, as while a page opens over the gallery and the cards shrink to nothing.
@MainActor
struct CardFaceRoomTests {
    private static let table = CardFace.Table(
        columns: [.init("Item"), .init("Cost", isNumber: true)], rows: [["Rent", "1,200"]])
    private static let messages = [CardFace.Message(author: "Ana", text: "Lunch?")]

    @Test(arguments: [CGSize(width: 192, height: 0), CGSize(width: 192, height: 4), CGSize(width: 0, height: 0)])
    func aTableOrAConversationDrawsOnAMatWithNoRoom(size: CGSize) throws {
        for face in [CardFace.table(Self.table), .conversation(Self.messages), .stack(.table(Self.table), behind: 2)] {
            let view = NSHostingView(rootView: CardFaceView(face: face, size: size).frame(width: 192, height: 128))
            view.frame = CGRect(x: 0, y: 0, width: 192, height: 128)
            view.layoutSubtreeIfNeeded()
            _ = try OffscreenRender.bitmap(of: view)
        }
    }
}
