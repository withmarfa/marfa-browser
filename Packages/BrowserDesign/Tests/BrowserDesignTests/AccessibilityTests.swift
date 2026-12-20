import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// What VoiceOver is given by the parts, walked in the accessibility tree of a window that is never shown.
@MainActor @Suite(.serialized) struct AccessibilityTests {
    @Test(arguments: [11, TextStyle.baseSize, 24])
    func everyControlOfEveryGalleryHasAName(textSize: CGFloat) async throws {
        for (part, gallery) in GalleryRenderTests.galleries {
            let tree = AccessibilityTree(gallery, textSize: textSize)
            defer { tree.close() }
            try await tree.settle()
            let unnamed = tree.unnamedControls.map { "\($0.role?.rawValue ?? "?") at \($0.frame)" }
            #expect(unnamed.isEmpty, "\(part) at \(textSize) has controls with no name: \(unnamed)")
        }
    }
}

extension AccessibilityTests {
    private func tree(_ view: some View) async throws -> AccessibilityTree {
        let tree = AccessibilityTree(view)
        try await tree.settle()
        return tree
    }

    @Test func quickAddsChipsAreButtonsThatNameTheirChoice() async throws {
        let tree = try await tree(QuickAddGallery())
        defer { tree.close() }
        let chips = tree.nodes.filter { $0.role == .button && $0.name.contains("Portuguese") }
        #expect(!chips.isEmpty)
        #expect(chips.allSatisfy { $0.name.contains("Language") })
    }

    @Test func quickAddsAddButtonsAreDisabledAndSayWhy() async throws {
        let tree = try await tree(QuickAddGallery())
        defer { tree.close() }
        let adds = tree.nodes.filter {
            $0.role == .button && $0.name.hasPrefix("Add") && !$0.name.hasPrefix("Add Text")
        }
        let dimmed = adds.filter { !$0.isEnabled }
        #expect(dimmed.count == 2, "Add and Add and Open of the one Quick Add that cannot add")
        #expect(dimmed.allSatisfy { $0.help == "Type a title first" })
        #expect(adds.filter(\.isEnabled).allSatisfy { $0.help.isEmpty })
    }

    @Test func aPaletteCommandThatCannotRunIsDisabledForVoiceOver() async throws {
        let tree = try await tree(PaletteGallery())
        defer { tree.close() }
        let commands = tree.nodes.filter { $0.role == .button && $0.name.hasPrefix("Copy Link") }
        #expect(commands.contains { !$0.isEnabled })
        #expect(commands.contains { $0.isEnabled })
    }

    @Test func aFavouritesRowSaysFavouriteAndAFilterNamesWhatItRemoves() async throws {
        let list = try await tree(ListRowGallery())
        defer { list.close() }
        #expect(list.nodes.contains { $0.name == "Favorite" })
        let filters = try await tree(TypeTabsGallery())
        defer { filters.close() }
        let removes = filters.nodes.filter { $0.role == .button && $0.name == "Remove Filter" }
        #expect(removes.count >= 2)
        #expect(removes.contains { $0.value.contains("travel") })
        #expect(removes.allSatisfy { !$0.value.isEmpty })
    }

    @Test func thePanelsPlaceIsNamedForWhatItSetsAndOffersAPress() async throws {
        let tree = try await tree(PanelGallery())
        defer { tree.close() }
        let place = try #require(tree.controls(named: "Place").first)
        #expect(place.value == "Library")
        #expect(place.canPress)
    }

    @Test func eachPropertysButtonIsNamedForItsProperty() async throws {
        let tree = try await tree(PanelPropertiesGallery())
        defer { tree.close() }
        let potSize = try #require(tree.controls(named: "Pot size").first)
        #expect(potSize.value == "24 cm")
        let notes = try #require(tree.controls(named: "Add Notes").first)
        #expect(notes.value.isEmpty)
        #expect(tree.controls(named: "Add").isEmpty)
    }
}

extension AccessibilityTests {
    @Test(arguments: [11, TextStyle.baseSize, 24])
    func anIconMenuAndTheBarsCommandMenuKeepTheirNamesAtEveryTextSize(textSize: CGFloat) async throws {
        let display = AccessibilityTree(IconMenu(.display, .display) { Button("List", action: {}) }, textSize: textSize)
        defer { display.close() }
        try await display.settle()
        #expect(display.controls(named: "Display").count == 1, "Display at \(textSize)")
        if textSize == TextStyle.baseSize {
            #expect(try #require(display.controls(named: "Display").first).canPress)
        }

        let command = Menu {
            Button("Copy Link", action: {})
        } label: {
            Label(Words.new, symbol: .plus)
        } primaryAction: {
        }
        .barCommandMenu(Text(Words.new))
        let new = AccessibilityTree(command, textSize: textSize)
        defer { new.close() }
        try await new.settle()
        #expect(new.unnamedControls.isEmpty, "New at \(textSize)")
        #expect(!new.controls(named: "New").isEmpty, "New at \(textSize)")
    }
}

extension AccessibilityTests {
    /// Each change Marfa did not take is read as its name and its whole reason, with its More menu's choices as actions,
    /// so VoiceOver reads a long reason in full, and the menu is named for the change it acts on.
    @Test func theStatusPopoversRefusedChangesAreReadWholeWithTheirActions() async throws {
        let reason = String(
            repeating: "This Mac did not send this change, because the file it needs was not saved. ", count: 3)
        let popover = StatusPopover(
            title: Text(verbatim: "Some changes were not accepted"),
            refused: [
                RefusedChange(
                    id: "a", name: "Trip notes", reason: reason, icon: nil, family: .of(type: "core.note"),
                    actions: [RefusedAction(id: "copy", title: "Copy Text")])
            ])
        let tree = AccessibilityTree(popover)
        defer { tree.close() }
        try await tree.settle()
        let whole = reason.trimmingCharacters(in: .whitespaces)
        let row = try #require(tree.nodes.first { $0.value.hasPrefix("Trip notes, ") && $0.value.contains(whole) })
        let actions =
            row.object.value(forKey: "accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? []
        #expect(actions.map { $0.name } == ["Copy Text"])
        #expect(!tree.controls(named: "More for Trip notes").isEmpty)
        #expect(tree.unnamedControls.isEmpty)
    }
}
