import BrowserCore
import Foundation
import SwiftUI

/// The editor for one item's title and text.
public enum ItemEditor {
    /// The commands the editor adds.
    ///
    /// The app lists them with every package's commands.
    public static let commands: [BrowserCommand] = []

    /// The folder that holds the built editor page.
    public static var pageFolder: URL? {
        Bundle.module.url(forResource: "Editor", withExtension: nil)
    }

    /// The editor for the item `itemID`.
    ///
    /// It reads and saves through `documents` and registers each text field it shows with `unsavedText`.
    @MainActor
    public static func pane(for itemID: String, documents: any ItemDocumentSource, unsavedText: UnsavedText) -> AnyView
    {
        AnyView(
            ContentUnavailableView(
                "Editor", systemImage: "pencil.line",
                description: Text("The editor for \(itemID) is being built.")))
    }
}
