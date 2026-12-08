import AppKit
import BrowserDesign
import SwiftUI
import Testing

@testable import ItemEditor

/// Draws the formatting bar to pictures, with no window on the screen, so it can be set beside the design.
///
/// It runs only when `ITEM_EDITOR_RENDER_DIR` names a folder to write to:
///
///     ITEM_EDITOR_RENDER_DIR=/tmp/editor swift test --disable-keychain --filter FormattingBarRenderTests
///
/// Each picture holds the bar in a paragraph and in a bold heading, at the widths where it gives groups to More, and
/// folded, in light or dark. The glass style is checked on the screen, since a window's cached drawing does not draw
/// Liquid Glass faithfully.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ITEM_EDITOR_RENDER_DIR"] != nil))
@MainActor struct FormattingBarRenderTests {
    @Test(arguments: [ColorScheme.light, .dark], InterfaceStyle.allCases)
    func drawsTheBar(colorScheme: ColorScheme, style: InterfaceStyle) throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ITEM_EDITOR_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "FormattingBar-\(style.rawValue)-\(colorScheme == .dark ? "dark" : "light")"
        let view = Gallery()
            .environment(\.interfaceStyle, style)
            .environment(\.colorScheme, colorScheme)
            .environment(\.locale, Locale(identifier: "en_GB"))
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: folder.appending(path: "\(name).png"))
    }

    private struct Gallery: View {
        var body: some View {
            VStack(alignment: .leading, spacing: Spacing.step24) {
                ForEach([760, 560, 420], id: \.self) { width in
                    bar(CaretState(), width: CGFloat(width))
                }
                bar(CaretState(marks: ["bold"], block: .heading(2)), width: 760)
                bar(CaretState(), width: 420, folded: true)
            }
            .padding(Spacing.step24)
            .background(DesignColor.sheet)
        }

        private func bar(_ caret: CaretState, width: CGFloat, folded: Bool = false) -> some View {
            FormattingControls(
                caret: caret, isFolded: .constant(folded), format: { _ in }, link: { _ in },
                normalizedAddress: { $0 }
            )
            .padding(.horizontal, Spacing.step16)
            .frame(width: width)
            .border(DesignColor.line)
        }
    }
}
