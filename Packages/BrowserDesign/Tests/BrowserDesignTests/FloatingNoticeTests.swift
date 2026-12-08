import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// A floating notice keeps to the width it is given, however many actions it has and however long its message.
@MainActor @Suite struct FloatingNoticeTests {
    nonisolated static let widths: [CGFloat] = [300, 420, 560]

    @Test(arguments: widths, [0, 3, 4])
    func aNoticeIsNoWiderThanItsPlace(width: CGFloat, actionCount: Int) {
        let host = NSHostingController(rootView: NarrowNotices.notice(actionCount: actionCount))
        let size = host.sizeThatFits(in: CGSize(width: width, height: 10_000))
        #expect(size.width <= width)
    }

    /// Draws the notices at each width, with the width outlined, so that a cut word or a button past the edge shows.
    ///
    /// It runs only when `BROWSER_DESIGN_RENDER_DIR` names a folder to write to.
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"] != nil),
        arguments: [ColorScheme.light, .dark])
    func drawsNarrowNotices(colorScheme: ColorScheme) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_DESIGN_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let host = NSHostingView(
            rootView: NarrowNotices(widths: Self.widths).environment(\.colorScheme, colorScheme).environment(
                \.locale, Locale(identifier: "en_GB")))
        host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let name = colorScheme == .dark ? "dark" : "light"
        try #require(bitmap.representation(using: .png, properties: [:])).write(
            to: folder.appending(path: "FloatingNotice-narrow-\(name).png"))
    }
}

/// Notices with no actions, three and four, side by side at each width, each width outlined.
private struct NarrowNotices: View {
    let widths: [CGFloat]

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step32) {
            ForEach(widths, id: \.self) { width in
                VStack(spacing: Spacing.step8) {
                    ForEach([0, 3, 4], id: \.self) { count in
                        Self.notice(actionCount: count)
                    }
                }
                .frame(width: width)
                .overlay { Rectangle().stroke(DesignColor.destructive, lineWidth: 1) }
            }
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }

    static func notice(actionCount: Int) -> FloatingNotice {
        let all = ["Copy Text", "Show in Finder", "Open the Copy", "Show the Item’s Text"]
        let message: String =
            switch actionCount {
            case 0: "The text is in Packing-list-for-the-long-weekend-in-Lisbon-and-Sintra-2026-12-08-09.14.md."
            case 3: "The text wasn’t saved. A copy of your text is in Lisbon in May (Text) 2026-12-08 09.14.md."
            default:
                "Marfa kept your text as a copy, “Lisbon in May (2)”. What you typed since is in "
                    + "Lisbon in May (Text) 2026-12-08 09.14.md."
            }
        return FloatingNotice(
            Text(verbatim: message), tone: actionCount == 3 ? .problem : .plain,
            actions: all.prefix(actionCount).map { FloatingNotice.Action(Text(verbatim: $0)) {} }, edge: .top,
            onDismiss: {})
    }
}
