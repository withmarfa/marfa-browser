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
        try write(
            PanelPropertiesGallery(), to: folder.appending(path: "PanelProperties-\(name).png"), in: colorScheme)
        try write(TagPickerGallery(), to: folder.appending(path: "TagPicker-\(name).png"), in: colorScheme)
        try write(TokenGallery(), to: folder.appending(path: "Tokens-\(name).png"), in: colorScheme)
        try write(ControlsGallery(), to: folder.appending(path: "Controls-\(name).png"), in: colorScheme)
        try write(NoticeGallery(), to: folder.appending(path: "Notice-\(name).png"), in: colorScheme)
        try write(ItemBarGallery(), to: folder.appending(path: "ItemBar-\(name).png"), in: colorScheme)
        try write(TypeTabsGallery(), to: folder.appending(path: "TypeTabs-\(name).png"), in: colorScheme)
        try write(PageTitleGallery(), to: folder.appending(path: "PageTitle-\(name).png"), in: colorScheme)
        try write(StatusPopoverGallery(), to: folder.appending(path: "StatusPopover-\(name).png"), in: colorScheme)
        try write(FilterEditorGallery(), to: folder.appending(path: "FilterEditor-\(name).png"), in: colorScheme)
        try write(ListRowGallery(), to: folder.appending(path: "ListRow-\(name).png"), in: colorScheme)
        try write(WaveformGallery(), to: folder.appending(path: "Waveform-\(name).png"), in: colorScheme)
        try write(HomePartsGallery(), to: folder.appending(path: "HomeParts-\(name).png"), in: colorScheme)
    }

    /// The floating parts as one glass container, with Reduce Transparency and Increase Contrast forced on.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheGlassPartsUnderAccessibilitySettings(colorScheme: ColorScheme) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        for (label, reduce, contrast) in [
            ("standard", false, ColorSchemeContrast.standard), ("reduce-transparency", true, .standard),
            ("increase-contrast", false, .increased),
        ] {
            try write(
                GlassPartsGallery().environment(\.reduceTransparencyOverride, reduce).environment(
                    \.interfaceStyle, .glass),
                to: folder.appending(path: "GlassParts-\(label)-\(name).png"), in: colorScheme,
                increasedContrast: contrast == .increased)
        }
    }

    private func write(
        _ view: some View, to url: URL, in colorScheme: ColorScheme, increasedContrast: Bool = false
    ) throws {
        let host = NSHostingView(
            rootView: view.environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key).environment(
                \.locale, Locale(identifier: "en_GB")))
        host.appearance = NSAppearance(
            named: increasedContrast
                ? (colorScheme == .dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua)
                : (colorScheme == .dark ? .darkAqua : .aqua))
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

/// A list with a notice and a selection bar floating over it, in one glass container.
struct GlassPartsGallery: View {
    var body: some View {
        GlassEffectContainer {
            VStack(spacing: Spacing.step8) {
                ForEach(0..<8, id: \.self) { row in
                    Text(verbatim: "Row \(row + 1): Packing list for Lisbon")
                        .textStyle(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, Spacing.step6)
                }
                Spacer(minLength: 0)
                HStack(spacing: Spacing.step8) {
                    SymbolIcon(.check)
                    Text(verbatim: "Moved 3 items to the bin").textStyle(.body)
                    Spacer(minLength: 0)
                    Text(verbatim: "Undo").textStyle(.body)
                }
                .padding(.horizontal, Spacing.statusInset)
                .padding(.vertical, Spacing.step8)
                .floatingSurface(in: .rect(cornerRadius: Radius.float), shadow: .float)
                SelectionBar(
                    count: 3,
                    actions: [
                        SelectionAction(.moveToLibrary, showsWord: true) {},
                        SelectionAction(.moveToBin) {},
                    ],
                    onDeselect: {})
            }
            .padding(Spacing.step16)
        }
        .foregroundStyle(DesignColor.text)
        .frame(width: 560, height: 420)
        .background(DesignColor.sheet)
    }
}
