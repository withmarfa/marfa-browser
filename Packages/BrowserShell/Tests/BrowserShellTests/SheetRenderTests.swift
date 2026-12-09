import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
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
            ("N12-Add-Web-Address-Wrong", .addWebAddress, "timeout.com"),
        ]
        for (page, kind, text) in sheets {
            try await draw(
                page, kind: kind, text: text, failure: false, folder: folder, name: name, colorScheme: colorScheme)
        }
        try await drawChangeType(folder: folder, name: name, colorScheme: colorScheme)
        try await drawAddTag(folder: folder, name: name, colorScheme: colorScheme)
        try await drawAddFilesResult(folder: folder, name: name, colorScheme: colorScheme)
    }

    /// Add Files after a try in which a text file, a folder and an unreadable file were not added, and one was.
    private func drawAddFilesResult(folder: URL, name: String, colorScheme: ColorScheme) async throws {
        let backend = FakeBackend()
        let directory = FileManager.default.temporaryDirectory.appending(path: "Ferry timetables")
        backend.failingFiles = ["notes.txt", "Ferry timetables", "locked.heic"]
        backend.failingFileError = AddFailure()
        backend.fileCopies = ["locked.heic": .unreadable]
        let model = AddFilesModel(
            files: [
                URL(filePath: "/tmp/notes.txt"), directory, URL(filePath: "/tmp/locked.heic"),
                URL(filePath: "/tmp/miradouro.heic"),
            ], destination: .init(id: "c", name: "Lisbon, May 2027"), maker: backend, afterTry: { _ in })
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        model.start()
        for _ in 0..<200 where model.check != .done { try await Task.sleep(for: .milliseconds(10)) }
        await model.add()
        try await render(
            AddFilesSheet(model: model, names: TypeNames(), onCancel: {}).clipShape(.rect(cornerRadius: Radius.float))
                .shadow(color: .black.opacity(0.18), radius: 24, y: 8),
            page: "N13-Add-Files-Not-Added", folder: folder, name: name, colorScheme: colorScheme,
            size: NSSize(width: PartSize.addFilesDialog + 48, height: 420))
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
        for _ in 0..<200 where model.isReading || model.current == nil { try await Task.sleep(for: .milliseconds(10)) }
        model.selected = plant.id
        for _ in 0..<200 where model.isReading { try await Task.sleep(for: .milliseconds(10)) }
        try await render(
            ChangeTypeForm(model: model).clipShape(.rect(cornerRadius: Radius.float))
                .shadow(color: .black.opacity(0.18), radius: 24, y: 8),
            page: "N12-Change-Type", folder: folder, name: name, colorScheme: colorScheme)
        model.disappear()
    }

    private func render(
        _ content: some View, page: String, folder: URL, name: String, colorScheme: ColorScheme,
        size: NSSize = NSSize(width: PartSize.dialog + 48, height: 280)
    ) async throws {
        let view =
            content
            .frame(width: size.width, height: size.height)
            .background(DesignColor.desk)
            .environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
            .environment(\.locale, Locale(identifier: "en_GB"))
        let host = NSHostingView(rootView: view.interfaceTextSize(RenderTextSize.points))
        host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(
            to: folder.appending(path: "\(page)-\(name).png"))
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
            SheetRenderView(model: model), page: page, folder: folder, name: name, colorScheme: colorScheme)
    }
}

private struct AddFailure: LocalizedError {
    var errorDescription: String? { "Marfa can’t be reached." }
}

private struct SheetRenderView: View {
    let model: NameSheetModel
    @FocusState private var focused: Bool

    var body: some View {
        NameSheetForm(model: model, focused: $focused)
            .clipShape(.rect(cornerRadius: Radius.float))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
    }
}
