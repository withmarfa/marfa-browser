import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// Draws each part's preview to a picture, with no window, so that a part can be looked at from the command line.
///
/// It runs only when `BROWSER_DESIGN_RENDER_DIR` names a folder to write to:
///
///     BROWSER_DESIGN_RENDER_DIR=/tmp/parts swift test --disable-keychain --filter GalleryRenderTests
///
/// Each picture is drawn in a window that is never put on the screen. The glass style and the desk's reach under
/// the bar are checked in Xcode's previews or in the app.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"] != nil))
@MainActor struct GalleryRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryGallery(colorScheme: ColorScheme) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        try write(DeskGallery(), to: folder.appending(path: "Desk-\(name).png"), in: colorScheme)
        try write(BottomBarGallery(), to: folder.appending(path: "BottomBar-\(name).png"), in: colorScheme)
        try write(SelectionBarGallery(), to: folder.appending(path: "SelectionBar-\(name).png"), in: colorScheme)
        try write(OpeningRowGallery(), to: folder.appending(path: "OpeningRow-\(name).png"), in: colorScheme)
        try write(PanelGallery(), to: folder.appending(path: "Panel-\(name).png"), in: colorScheme)
        try write(TokenGallery(), to: folder.appending(path: "Tokens-\(name).png"), in: colorScheme)
        try write(ControlsGallery(), to: folder.appending(path: "Controls-\(name).png"), in: colorScheme)
        try write(NoticeGallery(), to: folder.appending(path: "Notice-\(name).png"), in: colorScheme)
        try write(ItemBarGallery(), to: folder.appending(path: "ItemBar-\(name).png"), in: colorScheme)
        try write(TypeTabsGallery(), to: folder.appending(path: "TypeTabs-\(name).png"), in: colorScheme)
        try write(PageTitleGallery(), to: folder.appending(path: "PageTitle-\(name).png"), in: colorScheme)
        try write(StatusPopoverGallery(), to: folder.appending(path: "StatusPopover-\(name).png"), in: colorScheme)
        try write(FilterEditorGallery(), to: folder.appending(path: "FilterEditor-\(name).png"), in: colorScheme)
        try write(ListRowGallery(), to: folder.appending(path: "ListRow-\(name).png"), in: colorScheme)
        try write(HomePartsGallery(), to: folder.appending(path: "HomeParts-\(name).png"), in: colorScheme)
    }

    private func write(_ view: some View, to url: URL, in colorScheme: ColorScheme) throws {
        let host = NSHostingView(
            rootView: view.environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key).environment(
                \.locale, Locale(identifier: "en_GB")))
        host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        // A window that is never ordered onto the screen, so that the system's own controls draw.
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
