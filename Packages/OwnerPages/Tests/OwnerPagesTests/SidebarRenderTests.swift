import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import TestSupport
import Testing

@testable import OwnerPages

/// Draws the list of Your Marfa's sections, with Types as the current page, as the main window shows it.
///
/// It runs only when `OWNER_PAGES_RENDER_DIR` names a folder to write to. The list is drawn at each text size, with
/// the list unfocused and focused: a window never shown is never key, so focused is drawn by making the list first
/// responder and marking its rows emphasized, as the system does in the key window.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"] != nil))
@MainActor struct SidebarRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheSectionsUnfocusedAndFocused(colorScheme: ColorScheme) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for textSize in OffscreenRender.textSizes {
            for focused in [false, true] {
                let host = OffscreenHost(
                    Self.sidebar.interfaceTextSize(textSize).background(DesignColor.sheet), in: colorScheme,
                    size: NSSize(
                        width: TextScale.points(PartSize.sectionList, textSize: textSize),
                        height: TextScale.points(720, textSize: textSize)))
                if focused { Self.focus(host.view) }
                let name = "Sidebar-\(focused ? "focused" : "unfocused")-\(colorScheme == .dark ? "dark" : "light")"
                try host.write(to: OffscreenRender.url(folder.appending(path: "\(name).png"), at: textSize))
            }
        }
    }

    /// The list as the main window draws it, with Types current and the counts a Marfa might have.
    static var sidebar: some View {
        let counts: [YourMarfaSection: Int] = [.types: 31, .tags: 58, .plugins: 6, .hosts: 1, .signIns: 12, .keys: 4]
        let groups = YourMarfaGroup.allCases.compactMap { group -> SectionList<YourMarfaSection>.Group? in
            let places = OwnerPages.places.filter { $0.group == group }
            guard !places.isEmpty else { return nil }
            return SectionList.Group(
                heading: group == .overview ? nil : group.title,
                rows: places.map {
                    SectionList.Row(
                        value: $0.section, title: $0.title, icon: $0.symbol.map(SectionIcon.symbol) ?? .mark,
                        count: counts[$0.section])
                })
        }
        return SectionList(groups: groups, selection: .constant(YourMarfaSection.types), look: .currentPlace)
            .scrollContentBackground(.hidden)
    }

    /// Makes the list's table first responder and marks its rows emphasized, as a key window does.
    static func focus(_ root: NSView) {
        root.layoutSubtreeIfNeeded()
        guard let table = tables(in: root).first else { return }
        root.window?.makeFirstResponder(table)
        for row in 0..<table.numberOfRows {
            table.rowView(atRow: row, makeIfNecessary: false)?.isEmphasized = true
        }
    }

    private static func tables(in view: NSView) -> [NSTableView] {
        (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables(in:))
    }
}
