import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// Draws each small sheet of the design's N12 to a picture, in light and dark, with no window on the screen.
///
/// It runs only when `BROWSER_SHELL_RENDER_DIR` names a folder to write to. Each sheet sits on the desk, as the board
/// draws it. The sheet's window, veil and shadow are the system's, so they are not drawn.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"] != nil))
@MainActor struct SheetRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEverySmallSheet(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"

        let sheets: [(String, NameSheetKind, String)] = [
            ("N12-Save-As-View", .saveAsView, "Trip tasks"),
            ("N12-New-Collection", .newCollection, ""),
            (
                "N12-Rename-Collection", .renameCollection(id: "c1", current: "Lisbon, May 2027", version: 1),
                "Lisbon, May 2027"
            ),
            ("N12-Add-Web-Address", .addWebAddress, "https://www.timeout.com/lisbon"),
            ("N12-Add-Web-Address-Wrong", .addWebAddress, "timeout"),
            ("N12-Add-Web-Address-Bare", .addWebAddress, "timeout.com/lisbon"),
        ]
        for (page, kind, text) in sheets {
            try await draw(
                page, kind: kind, text: text, failure: false, folder: folder, name: name, colorScheme: colorScheme)
        }
        try await drawNewView(folder: folder, name: name, colorScheme: colorScheme)
        try await drawChangeType(folder: folder, name: name, colorScheme: colorScheme)
        try await drawAddTag(folder: folder, name: name, colorScheme: colorScheme)
        try await drawPartsFilter(folder: folder, name: name, colorScheme: colorScheme)
    }

    /// The Feed's filter popover with attached items and comments shown, at the limit of conditions it can hold.
    private func drawPartsFilter(folder: URL, name: String, colorScheme: ColorScheme) async throws {
        let backend = FakeBackend()
        backend.tagList = [TagUse(name: "lisbon-2027", count: 23)]
        let catalog = MarfaCatalog(backend: backend)
        await catalog.read()
        var draft = FilterDraft(ListNarrowing(tags: ["lisbon-2027"]), offersParts: true)
        draft.add()
        draft.change(draft.conditions[1].id, to: .part)
        try await render(
            FilterConditionsEditor(draft: .constant(draft), catalog: catalog)
                .surface(DesignColor.panel, in: RoundedRectangle(cornerRadius: Radius.float), shadow: .float),
            page: "K02-Filter-Attachments", folder: folder, name: name, colorScheme: colorScheme, height: 200)
    }

    /// New View as it opens, with no conditions, and with a name and two conditions.
    private func drawNewView(folder: URL, name: String, colorScheme: ColorScheme) async throws {
        let backend = FakeBackend()
        backend.tagList = [TagUse(name: "lisbon-2027", count: 23)]
        let catalog = MarfaCatalog(backend: backend)
        await catalog.read()
        let model = NameSheetModel(.newView, unsaved: UnsavedText(), save: { _, _ in nil }, close: {})
        try await render(
            SheetRenderView(model: model, catalog: catalog), page: "N12-New-View", folder: folder, name: name,
            colorScheme: colorScheme, height: 320)
        model.text = "Lisbon trip"
        model.conditions?.add(.tag)
        model.conditions?.conditions[0].value = "lisbon-2027"
        model.conditions?.add(.type)
        model.conditions?.conditions[1].isNegated = true
        model.conditions?.conditions[1].value = "core.file"
        try await render(
            SheetRenderView(model: model, catalog: catalog), page: "N12-New-View-Conditions", folder: folder,
            name: name, colorScheme: colorScheme, height: 400)
    }

    /// Add Tag for three items, one of which carries a tag, with a few letters typed.
    private func drawAddTag(folder: URL, name: String, colorScheme: ColorScheme) async throws {
        let model = TagPickerModel(
            ids: ["a", "b", "c"], carriers: ["lisbon-2027": ["a"]],
            use: [TagUse(name: "lisbon-2027", count: 23), TagUse(name: "lisbon", count: 4)], unsaved: UnsavedText(),
            setTag: { _, _ in TagChange(kept: [], problem: nil) })
        model.query = "lis"
        try await render(
            TagSheetForm(model: model, count: 3, note: nil, done: {}).clipShape(.rect(cornerRadius: Radius.float))
                .shadow(color: .black.opacity(0.18), radius: 24, y: 8),
            page: "N10-Add-Tag", folder: folder, name: name, colorScheme: colorScheme)
    }

    /// Change Type with a type that requires a field, which is empty, as the board draws it.
    private func drawChangeType(folder: URL, name: String, colorScheme: ColorScheme) async throws {
        let plant = TypeEntry(id: "app.plant", label: "Plant", plural: "Plants")
        let model = ChangeTypeModel(
            types: [plant, TypeEntry(id: "core.note", label: "Note", plural: "Notes")], unsaved: UnsavedText(),
            current: { "core.note" }, read: { _ in [RequiredField(name: "species", label: "Species")] },
            save: { _, _ in nil }, close: {})
        model.appear()
        try await reach { !model.isReading && model.current != nil }
        model.selected = plant.id
        try await reach { !model.isReading }
        try await render(
            ChangeTypeForm(model: model).clipShape(.rect(cornerRadius: Radius.float))
                .shadow(color: .black.opacity(0.18), radius: 24, y: 8),
            page: "N12-Change-Type", folder: folder, name: name, colorScheme: colorScheme)
        model.disappear()
    }

    private func render(
        _ content: some View, page: String, folder: URL, name: String, colorScheme: ColorScheme,
        height: CGFloat = 280
    ) async throws {
        for textSize in OffscreenRender.textSizes {
            // The dialog is as wide as its width at the text size, and as tall as it needs, in the room round it.
            let size = NSSize(
                width: TextScale.points(PartSize.dialog, textSize: textSize) + 48, height: height * textSize / 13)
            try OffscreenRender.write(
                content.frame(width: size.width, height: size.height).background(DesignColor.desk)
                    .interfaceTextSize(textSize),
                to: OffscreenRender.url(folder.appending(path: "\(page)-\(name).png"), at: textSize),
                in: colorScheme, size: size)
        }
    }

    private func draw(
        _ page: String, kind: NameSheetKind, text: String, failure: Bool, folder: URL, name: String,
        colorScheme: ColorScheme
    ) async throws {
        let model = NameSheetModel(
            kind, unsaved: UnsavedText(), save: { _, _ in failure ? "Marfa can’t be reached." : nil }, close: {})
        model.text = text
        if failure { await model.submit() }
        try await render(
            SheetRenderView(model: model, catalog: MarfaCatalog(backend: FakeBackend())), page: page, folder: folder,
            name: name, colorScheme: colorScheme)
    }
}

private struct SheetRenderView: View {
    let model: NameSheetModel
    let catalog: MarfaCatalog
    @FocusState private var focused: Bool

    var body: some View {
        NameSheetForm(model: model, catalog: catalog, focused: $focused)
            .clipShape(.rect(cornerRadius: Radius.float))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
    }
}
