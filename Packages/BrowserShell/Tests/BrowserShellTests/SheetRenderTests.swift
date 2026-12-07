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
            ("N12-Rename-Collection", .renameCollection(current: "Lisbon, May 2027"), "Lisbon, May 2027"),
            ("N12-Add-Web-Address", .addWebAddress, "https://www.timeout.com/lisbon"),
            ("N12-Add-Web-Address-Wrong", .addWebAddress, "timeout.com"),
            ("N12-Add-Tag", .addTag(count: 3), "lisbon"),
        ]
        for (page, kind, text) in sheets {
            try await draw(
                page, kind: kind, text: text, failure: false, folder: folder, name: name, colorScheme: colorScheme)
        }
        try await draw(
            "N12-Add-Tag-Failed", kind: .addTag(count: 3), text: "lisbon", failure: true, folder: folder, name: name,
            colorScheme: colorScheme)
    }

    private func draw(
        _ page: String, kind: NameSheetKind, text: String, failure: Bool, folder: URL, name: String,
        colorScheme: ColorScheme
    ) async throws {
        let model = NameSheetModel(
            kind, unsaved: UnsavedText(), save: { _ in failure ? "Marfa can’t be reached." : nil }, close: {})
        model.text = text
        if failure { await model.submit() }
        let size = NSSize(width: PartSize.dialog + 48, height: 280)
        let view = SheetRenderView(model: model)
            .frame(width: size.width, height: size.height)
            .background(DesignColor.desk)
            .environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
            .environment(\.locale, Locale(identifier: "en_GB"))
        let host = NSHostingView(rootView: view)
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
}

private struct SheetRenderView: View {
    let model: NameSheetModel
    @FocusState private var focused: Bool

    var body: some View {
        NameSheetForm(model: model, suggestions: [], focused: $focused)
            .clipShape(.rect(cornerRadius: Radius.float))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
    }
}
