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
/// Each part is drawn in light and dark, with and without Increase Contrast, in a window that is never put on the
/// screen. The glass style and the desk's reach under the bar are checked in Xcode's previews or in the app.
///
/// The increased-contrast pictures use the high-contrast appearance, but the system applies a color set's
/// high-contrast values only when the person turns the setting on, so the design's own colors keep their standard
/// values in them. `TokenTests` checks those values from the catalog.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"] != nil))
@MainActor struct GalleryRenderTests {
    /// The interface's text size to draw at: `BROWSER_TEXT_SIZE` in points, or the base size.
    static var textSize: CGFloat {
        ProcessInfo.processInfo.environment["BROWSER_TEXT_SIZE"].flatMap(Double.init).map { CGFloat($0) }
            ?? TextStyle.baseSize
    }

    @Test(arguments: [ColorScheme.light, .dark], [ColorSchemeContrast.standard, .increased])
    func drawsEveryGallery(colorScheme: ColorScheme, contrast: ColorSchemeContrast) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = (colorScheme == .dark ? "dark" : "light") + (contrast == .increased ? "-increased-contrast" : "")
        let galleries: [(String, AnyView)] = [
            ("Desk", AnyView(DeskGallery())), ("BottomBar", AnyView(BottomBarGallery())),
            ("SelectionBar", AnyView(SelectionBarGallery())), ("OpeningRow", AnyView(OpeningRowGallery())),
            ("Panel", AnyView(PanelGallery())), ("PanelProperties", AnyView(PanelPropertiesGallery())),
            ("TagPicker", AnyView(TagPickerGallery())), ("Tokens", AnyView(TokenGallery())),
            ("Controls", AnyView(ControlsGallery())), ("Notice", AnyView(NoticeGallery())),
            ("Advice", AnyView(AdviceGallery())),
            ("ItemBar", AnyView(ItemBarGallery())), ("TypeTabs", AnyView(TypeTabsGallery())),
            ("PageTitle", AnyView(PageTitleGallery())), ("StatusPopover", AnyView(StatusPopoverGallery())),
            ("FilterEditor", AnyView(FilterEditorGallery())), ("ListRow", AnyView(ListRowGallery())),
            ("Waveform", AnyView(WaveformGallery())),
            ("PlayControls", AnyView(PlayControlsGallery())), ("HomeParts", AnyView(HomePartsGallery())),
            ("SurfaceGroup", AnyView(SurfaceGroupGallery())), ("FloatingNotice", AnyView(FloatingNoticeGallery())),
            ("PageContainer", AnyView(PageContainerGallery())), ("ItemHeading", AnyView(ItemHeadingGallery())),
            ("Bar", AnyView(BarGallery())), ("Palette", AnyView(PaletteGallery())),
            ("ActionsPanel", AnyView(ActionsPanelGallery())),
            ("QuickAdd", AnyView(QuickAddGallery())), ("AddFilesDialog", AnyView(AddFilesDialogGallery())),
            ("NewItemPlace", AnyView(NewItemPlaceGallery())), ("PlainTextArea", AnyView(PlainTextAreaGallery())),
            ("CardMosaic", AnyView(CardMosaicGallery())), ("SetupWindow", AnyView(SetupWindowGallery())),
        ]
        for (part, gallery) in galleries {
            try write(
                gallery, to: folder.appending(path: "\(part)-\(name).png"), in: colorScheme,
                increasedContrast: contrast == .increased)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], InterfaceStyle.allCases)
    func drawsSelectionControls(colorScheme: ColorScheme, style: InterfaceStyle) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "SelectionControls-\(style.rawValue)-\(colorScheme == .dark ? "dark" : "light").png"
        try write(
            SelectionBarGallery().environment(\.interfaceStyle, style), to: folder.appending(path: name),
            in: colorScheme)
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
                \.locale, Locale(identifier: "en_GB")
            ).interfaceTextSize(Self.textSize))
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
                FloatingNotice(
                    Text(verbatim: "Moved 3 items to the bin"), tone: .done,
                    actions: [.init(Text(verbatim: "Undo")) {}], onDismiss: {})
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
