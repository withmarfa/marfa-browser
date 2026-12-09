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

    /// The editor for the item `itemID`, whose heading shows `heading` under the title.
    ///
    /// It reads and saves through `documents` and registers each text field it shows with `unsavedText`. A link in the
    /// text opens through `navigation`, and `links` says what a link names and which titles to offer after `[[`.
    /// `rescue` is where text a save did not keep is written, and `reports` tells the person at once of text an editor
    /// could not save as its pane went, such as when its window closed. A document that reports where its item stands
    /// (`DocumentPresenceReporting`) lets the editor show an item that has not reached this Mac yet, or was moved to
    /// the Bin or deleted elsewhere while it is open.
    @MainActor
    public static func pane(
        for itemID: String, heading: ItemHeadingLines = ItemHeadingLines(), documents: any ItemDocumentSource,
        unsavedText: UnsavedText, preferences: AppPreferences, navigation: NavigationHub,
        links: any ItemLinkSource = NoLinks(), rescue: TextRescue = .standard(),
        reports: UnkeptTextReports? = nil
    ) -> AnyView {
        AnyView(
            EditorPane(
                itemID: itemID, heading: heading, documents: documents, unsavedText: unsavedText,
                preferences: preferences, navigation: navigation, links: links, rescue: rescue, reports: reports))
    }
}
