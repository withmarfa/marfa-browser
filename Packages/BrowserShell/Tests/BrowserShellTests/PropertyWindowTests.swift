import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// The panel's and the New page's property controls in a real window that is made but never shown.
    @MainActor @Suite(.serialized) struct PropertyWindowTests {
        private let required = String(localized: DesignWords.required.text)

        /// The panel as the item page draws it, over a task whose status is not set.
        private struct PanelProbe: View {
            let model: PropertyEditModel
            let kind: PropertyKind

            var body: some View {
                Panel {
                    PanelPlace(.library) { _ in }
                    PropertiesSection(
                        itemID: "a", itemType: "core.task", itemName: "Trip", version: 3,
                        rows: ItemProperties.rows(
                            of: [
                                TypeProperty(
                                    name: "status", label: "Status", change: PropertyField(name: "status", kind: kind))
                            ], lineage: ["core.task"], values: [:]),
                        model: model, reload: {})
                }
                .frame(width: 300, height: 600)
            }
        }

        private func settle(_ window: NSWindow, until reached: () -> Bool = { true }) async throws {
            for _ in 0..<5 {
                pass(window)
                try await Task.sleep(for: .milliseconds(20))
            }
            pass(window)
            try await reach {
                if reached() { return true }
                pass(window)
                return false
            }
        }

        private func pass(_ window: NSWindow) {
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        private func press(
            _ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16 = 0, in window: NSWindow
        ) {
            pass(window)
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard
                    let event = NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, characters: characters,
                        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
                else { continue }
                if type == .keyDown, window.performKeyEquivalent(with: event) { continue }
                window.sendEvent(event)
            }
        }

        private func escape(in window: NSWindow) { press("\u{1B}", code: 53, in: window) }

        private func type(_ text: String, in window: NSWindow) {
            for character in text { press(String(character), in: window) }
        }

        // MARK: The saved panel

        @Test(arguments: [
            PropertyKind.choice([PropertyChoice(value: "not_started"), PropertyChoice(value: "done")]), .boolean,
        ])
        func escapeClosesAChoiceEditorInThePanelAndWritesNothing(kind: PropertyKind) async throws {
            let backend = FakeBackend()
            let unsaved = UnsavedText()
            let model = PropertyEditModel(
                editing: backend, unsaved: unsaved, setAside: SetAsideChanges(editing: backend, unsaved: unsaved))
            let window = KeyWindow(
                contentRect: NSRect(x: 0, y: 0, width: 300, height: 600), styleMask: [.titled], backing: .buffered,
                defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: PanelProbe(model: model, kind: kind))
            window.contentView = host
            defer { window.close() }
            let tree = AccessibilityTree(root: host)
            try await settle(window)

            tree.nodes.first { $0.role == .checkBox }?.press()
            try await settle(window) { !tree.controls(named: "Add Status").isEmpty }
            let add = try #require(tree.controls(named: "Add Status").first)
            add.press()
            try await settle(window) { model.draft != nil }
            #expect(model.draft?.name == "status")

            escape(in: window)
            try await settle(window) { model.draft == nil }
            #expect(model.draft == nil)
            #expect(backend.propertiesSet.isEmpty)
            #expect(unsaved.count == 0)
        }

        // MARK: The New page

        private func makeRig() async -> Rig {
            let rig = Rig(world: [.make("a", title: "Lisbon in May")], place: .allItems)
            rig.backend.typeList = NewItemTests.types + [TypeEntry(id: "core.task", label: "Task", plural: "Tasks")]
            rig.backend.forms = [
                "core.task": NewItemForm(
                    type: "core.task", bodyField: "body",
                    fields: [
                        NewItemField(
                            name: "status", label: "Status",
                            kind: .choice([PropertyChoice(value: "not_started"), PropertyChoice(value: "in_progress")]))
                    ]),
                "app.plant": NewItemForm(
                    type: "app.plant", bodyField: "body",
                    fields: [
                        NewItemField(name: "species", label: "Species", kind: .text, required: true)
                    ]),
            ]
            await rig.marfa.catalog.read()
            return rig
        }

        private func makeWindow(_ rig: Rig) -> NSWindow {
            let window = KeyWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(
                rootView: ShellWindow(model: rig.model, homeAttention: { AnyView(EmptyView()) }))
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            return window
        }

        @Test func escapeInANewPagesFieldPutsItBackAndLeavesThePageAsItIs() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "app.plant")
            let page = try #require(rig.model.sheets.newItem)
            try await reach { page.form != nil }
            try await settle(window)
            type("Monstera", in: window)
            press("\r", .command, code: 36, in: window)
            type("Mon", in: window)
            #expect(page.properties["species"] == .text("Mon"))

            escape(in: window)
            try await settle(window)
            #expect(page.properties["species"].flatMap(NewItemModel.words) == nil, "The field is put back.")
            #expect(page.title == "Monstera")
            #expect(rig.model.sheets.newItem === page, "The page stays.")
            #expect(rig.model.sheets.newItemLeave == nil, "The page asks nothing yet.")

            escape(in: window)
            try await settle(window) { rig.model.sheets.newItemLeave != nil }
            #expect(rig.model.sheets.newItemLeave != nil, "A second Escape, outside a field, asks as it did.")
            rig.model.sheets.keepEditingNewItem()
        }

        @Test func aStatusOnTheNewPageReadsInWordsAndEscapePutsItBack() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.task")
            let page = try #require(rig.model.sheets.newItem)
            try await reach { page.form != nil }
            try await settle(window)
            let tree = AccessibilityTree(root: try #require(window.contentView))
            try #require(tree.controls(named: "Show Panel").first).press()
            // A new item's panel starts with every field shown, so Status offers Add at once.
            try await settle(window) { !tree.controls(named: "Add Status").isEmpty }
            try #require(tree.controls(named: "Add Status").first).press()
            try await settle(window) { tree.nodes.contains { $0.role == .popUpButton && $0.name == "Status" } }

            let inProgress = DesignWords.statusInProgress.string
            #expect(inProgress != "in_progress")
            page.set("status", to: .text("in_progress"))
            try await settle(window) { tree.nodes.contains { $0.role == .popUpButton && $0.value == inProgress } }
            #expect(tree.nodes.contains { $0.role == .popUpButton && $0.name == "Status" && $0.value == inProgress })

            // Escape puts the status back, and the row offers to add one again.
            escape(in: window)
            try await settle(window) { !tree.controls(named: "Add Status").isEmpty }
            #expect(page.properties["status"] == nil)
            #expect(rig.model.sheets.newItemLeave == nil)
        }

        // MARK: The Due editor

        @Test(arguments: [11.0, 13.0, 24.0])
        func removeTimeStaysOnOneLineInTheNarrowPanel(textSize: Double) async throws {
            let scale = textSize / 13
            let narrow = 300 - 32 - 8 - 80 * scale
            func height(of width: Double) async throws -> Double {
                let tree = AccessibilityTree(
                    PropertyInput(
                        label: "Due", kind: .dateTime, entry: .date(.now), placeholder: Text(verbatim: "Due"),
                        choiceWords: { $0 }, set: { _ in }, cancel: {}
                    )
                    .frame(width: width, alignment: .leading), size: CGSize(width: width, height: 200),
                    textSize: textSize)
                defer { tree.close() }
                try await tree.settle()
                return try #require(tree.controls(named: "Remove Time").first).frame.height
            }
            let alone = try await height(of: 600)
            let squeezed = try await height(of: narrow)
            #expect(
                abs(squeezed - alone) < 1, "Remove Time is \(squeezed) high in \(narrow) points, and \(alone) alone")
        }
    }
}

private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
