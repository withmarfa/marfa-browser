import AppKit
import Testing

@testable import ItemEditor

@MainActor
struct EditorContextMenuTests {
    private func item(_ title: String, identifier: String? = nil, tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.tag = tag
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
        menu.addItem(item("Cut", identifier: "forwardContextMenuAction:", tag: 13))
        menu.addItem(
            submenu(
                "Spelling and Grammar", identifier: "WKMenuItemIdentifierSpellingMenu",
                [
                    item("Show Spelling and Grammar", identifier: "WKMenuItemIdentifierShowSpellingPanel"),
                    item("Check Spelling While Typing", identifier: "WKMenuItemIdentifierCheckSpellingWhileTyping"),
                    // As WebKit makes it: a tag and the generic action's name, not an item identifier of its own.
                    item("Correct Spelling Automatically", identifier: "forwardContextMenuAction:", tag: 62),
                ]))
        menu.addItem(
            submenu(
                "Substitutions", identifier: "WKMenuItemIdentifierSubstitutionsMenu",
                [
                    item("Smart Quotes", identifier: "WKMenuItemIdentifierSmartQuotes"),
                    item("Text Replacement", identifier: "WKMenuItemIdentifierTextReplacement"),
                ]))
        menu.addItem(item("Smart Dashes", identifier: "WKMenuItemIdentifierSmartDashes"))

        EditorWebKitView.removeWordChangingItems(from: menu)

        #expect(
            titles(menu) == [
                "Copy", "Cut", "Spelling and Grammar", "Show Spelling and Grammar", "Check Spelling While Typing",
            ])
    }
}
