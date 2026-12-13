import AppKit
import Testing

@testable import ItemEditor

@MainActor
struct EditorContextMenuTests {
    private func item(_ title: String, identifier: String? = nil, action: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action.map(NSSelectorFromString), keyEquivalent: "")
        item.identifier = identifier.map { NSUserInterfaceItemIdentifier(rawValue: $0) }
        return item
    }

    private func submenu(_ title: String, identifier: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let parent = item(title, identifier: identifier)
        parent.submenu = NSMenu(title: title)
        items.forEach(parent.submenu!.addItem)
        return parent
    }

    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.flatMap { [$0.title] + ($0.submenu.map(titles) ?? []) }
    }

    @Test func theMenuKeepsNothingThatTurnsTextReplacementCorrectionOrSmartQuotesBackOn() {
        let menu = NSMenu()
        menu.addItem(item("Copy", identifier: "WKMenuItemIdentifierCopy"))
        menu.addItem(
            submenu(
                "Spelling and Grammar", identifier: "WKMenuItemIdentifierSpellingMenu",
                [
                    item("Show Spelling and Grammar", identifier: "WKMenuItemIdentifierShowSpellingPanel"),
                    item("Check Spelling While Typing", identifier: "WKMenuItemIdentifierCheckSpellingWhileTyping"),
                    item("Correct Spelling Automatically", action: "toggleAutomaticSpellingCorrection:"),
                ]))
        menu.addItem(
            submenu(
                "Substitutions", identifier: "WKMenuItemIdentifierSubstitutionsMenu",
                [
                    item("Smart Quotes", identifier: "WKMenuItemIdentifierSmartQuotes"),
                    item("Text Replacement", identifier: "WKMenuItemIdentifierTextReplacement"),
                ]))
        menu.addItem(item("Smart Dashes", action: "toggleAutomaticDashSubstitution:"))

        EditorWebKitView.removeWordChangingItems(from: menu)

        #expect(
            titles(menu) == [
                "Copy", "Spelling and Grammar", "Show Spelling and Grammar", "Check Spelling While Typing",
            ])
    }
}
