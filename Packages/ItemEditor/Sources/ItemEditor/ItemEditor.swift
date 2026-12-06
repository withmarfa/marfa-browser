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
    /// It reads and saves through `documents` and registers each text field it shows with `unsavedText`. A link in the
    /// text opens through `navigation`, and `links` says what a link names and which titles to offer after `[[`.
    /// `rescue` is where text a save did not keep is written.
    ///
    /// - Parameter presence: Says whether the item is still there, for a document that can tell. The editor then shows
    ///   an item deleted elsewhere while it is open.
    @MainActor
    public static func pane(
        for itemID: String, documents: any ItemDocumentSource, unsavedText: UnsavedText, preferences: AppPreferences,
        navigation: NavigationHub, links: any ItemLinkSource = NoLinks(), rescue: TextRescue = .standard(),
        presence: @escaping @MainActor (_ document: any ItemDocument) -> AsyncStream<ItemPresence>? = { _ in nil }
    ) -> AnyView {
        AnyView(
            EditorPane(
                itemID: itemID, documents: documents, unsavedText: unsavedText, preferences: preferences,
                navigation: navigation, links: links, rescue: rescue, presence: presence))
    }
}
