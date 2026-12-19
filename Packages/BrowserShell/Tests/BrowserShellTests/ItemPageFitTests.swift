import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import TestSupport
import Testing

import enum Marfa.ItemState

@testable import BrowserShell

/// An item page drawn in a frame the size of a window's page keeps its bar, its title and its last control inside the
/// frame, at the base and the largest text size.
///
/// A page taller than the room it is given is centred on it by SwiftUI, which pushes the bar above the window. With
/// `BROWSER_SHELL_ITEM_RENDER_DIR` set, each page is also drawn there.
@MainActor struct ItemPageFitTests {
    private static let size = CGSize(width: 1040, height: 640)
    private static let title = "Reading log"

    private static let manyRows = TablePage(
        columns: [CardTable.Column("Book"), CardTable.Column("Pages", isNumber: true)],
        rows: (0..<100).map { TablePage.Row(id: "\($0)", cells: [.text("Book \($0)"), .number(Double(200 + $0))]) },
        next: "more")

    @Test(arguments: [13, 24] as [CGFloat])
    func aTableWithMoreRowsFitsItsPage(textSize: CGFloat) async throws {
        let tree = try await page(
            "table-fits", type: "core.table", detail: ItemDetail(properties: ["body": .string("Books read in 2026.")]),
            table: Self.manyRows, textSize: textSize,
            until: { $0.controls(named: Words.showMoreRows.string).count == 1 })
        defer { tree.close() }
        try expectInside(tree, Words.showMoreRows.string)
    }

    @Test(arguments: [13, 24] as [CGFloat])
    func aNoteInTheBinFitsItsPage(textSize: CGFloat) async throws {
        let text = (1...200).map { "Line \($0) of a long note in the Bin." }.joined(separator: "\n")
        let tree = try await page(
            "bin-note-fits", type: "core.note", inBin: true, detail: ItemDetail(properties: ["body": .string(text)]),
            textSize: textSize, until: { !$0.controls(named: DesignWords.restore.string).isEmpty })
        defer { tree.close() }
        try expectInside(tree, DesignWords.restore.string)
    }

    @Test(arguments: [13, 24] as [CGFloat])
    func aTableInTheBinFitsItsPage(textSize: CGFloat) async throws {
        let tree = try await page(
            "bin-table-fits", type: "core.table", inBin: true, table: Self.manyRows, textSize: textSize,
            until: { $0.nodes.contains { $0.value == Words.rowsShowWhenRestored.string } })
        defer { tree.close() }
        try expectInside(tree, Words.rowsShowWhenRestored.string)
    }

    /// The bar's info button, the page's title and `last` each lie inside the page's frame.
    private func expectInside(
        _ tree: AccessibilityTree, _ last: String, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let window = try #require(tree.window)
        let frame = window.convertToScreen(tree.host.convert(tree.host.bounds, to: nil))
        for name in [DesignWords.showPanel.string, Self.title, last] {
            let node = try #require(tree.nodes.first { $0.name == name || $0.value == name }, "\(name) is not drawn")
            #expect(
                frame.contains(node.frame), "\(name) at \(node.frame) is outside \(frame)",
                sourceLocation: sourceLocation)
        }
    }

    private func page(
        _ name: String, type: String, inBin: Bool = false, detail: ItemDetail? = nil, table: TablePage? = nil,
        textSize: CGFloat, until reached: (AccessibilityTree) -> Bool
    ) async throws -> AccessibilityTree {
        let view = ItemPageHarness.make(title: Self.title, type: type, inBin: inBin, detail: detail, table: table)
            .environment(\.deskWidth, Self.size.width)
            .background(DesignColor.sheet)
            .frame(width: Self.size.width, height: Self.size.height)
        let tree = AccessibilityTree(view.environment(\.colorScheme, .light), size: Self.size, textSize: textSize)
        tree.host.appearance = NSAppearance(named: .aqua)
        try await tree.settle(until: { reached(tree) })
        if let folder = ProcessInfo.processInfo.environment["BROWSER_SHELL_ITEM_RENDER_DIR"] {
            let url = URL(fileURLWithPath: folder).appending(path: "\(name)-light.png")
            try OffscreenRender.png(OffscreenRender.bitmap(of: tree.host))
                .write(to: OffscreenRender.url(url, at: textSize))
        }
        return tree
    }
}

extension ItemPageHarness {
    /// The page of the item with the ID `item`, read from fakes.
    static func make(
        title: String, type: String, inBin: Bool = false, detail: ItemDetail? = nil, table: TablePage? = nil
    ) -> ItemPageHarness {
        let backend = FakeBackend()
        backend.detail = detail
        if let table { backend.tablePages = [nil: table] }
        let source = FakeSource()
        source.world = [.make("item", title: title, type: type, state: inBin ? .trashed : .active, updated: .now)]
        let types = TypeNames([
            TypeEntry(id: "core.note", label: "Note", plural: "Notes", icon: "lucide:sticky-note"),
            TypeEntry(id: "core.table", label: "Table", plural: "Tables", icon: "lucide:table"),
        ])
        let unsaved = UnsavedText()
        let actions = ItemPageActions(
            close: {}, restore: {}, setTier: { _ in }, setArchived: { _ in }, setFavourite: { _ in true },
            openItem: { _ in }, copyLink: {}, openInWindow: {}, moveToBin: {}, fileCommands: ItemFileCommands())
        return ItemPageHarness(
            watcher: ItemWatcher(itemID: "item", source: source),
            context: ItemPageContext(
                panes: PaneProviders(), files: backend, reader: backend, forms: backend, types: types,
                actions: actions,
                editing: PanelEditing(
                    backend: backend,
                    properties: PropertyEditModel(
                        editing: backend, unsaved: unsaved,
                        setAside: SetAsideChanges(editing: backend, unsaved: unsaved)),
                    unsaved: unsaved),
                webPictures: .ask),
            beside: false, panel: false)
    }
}
