import AppKit
import SwiftUI
import TestSupport
import Testing

@testable import BrowserDesign

/// The current-place list of sections in a window that is never shown: with the keyboard on the list, the Up and Down
/// Arrows go from row to row across the groups and stop at either end, and VoiceOver hears the row the list is on as
/// selected.
@MainActor @Suite(.serialized) struct SectionListKeyboardTests {
    @Observable final class Place {
        var value = "types"
    }

    private static let groups: [SectionList<String>.Group] = [
        .init(heading: nil, rows: [.init(value: "overview", title: "Overview", icon: .mark)]),
        .init(
            heading: "What it holds",
            rows: [
                .init(value: "types", title: "Types", icon: .symbol("cube"), count: 31),
                .init(value: "tags", title: "Tags", icon: .symbol("tag"), count: 58),
            ]),
        .init(heading: "How it runs", rows: [.init(value: "backups", title: "Backups", icon: .symbol("gearshape"))]),
    ]

    private static let down = (String(UnicodeScalar(NSDownArrowFunctionKey) ?? " "), UInt16(125))
    private static let up = (String(UnicodeScalar(NSUpArrowFunctionKey) ?? " "), UInt16(126))

    /// The list in a tree VoiceOver reads, with the keyboard on it as a click on a row puts it there.
    private func open(_ place: Place) async throws -> AccessibilityTree {
        let list = SectionList(
            groups: Self.groups, selection: Binding(get: { place.value }, set: { place.value = $0 }),
            look: .currentPlace)
        let tree = AccessibilityTree(list, size: CGSize(width: 260, height: 340))
        try await tree.settle()
        let table = try #require(Self.tables(in: tree.host).first)
        #expect(tree.window.makeFirstResponder(table))
        try await tree.settle()
        return tree
    }

    private func press(_ key: (String, UInt16), in window: NSWindow) async throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: key.0,
                    charactersIgnoringModifiers: key.0, isARepeat: false, keyCode: key.1))
            window.sendEvent(event)
        }
        try await settle(window)
    }

    @Test func theArrowsGoFromRowToRowAcrossTheGroups() async throws {
        let place = Place()
        let tree = try await open(place)
        defer { tree.close() }

        try await press(Self.down, in: tree.window)
        #expect(place.value == "tags")
        try await press(Self.down, in: tree.window)
        #expect(place.value == "backups")
        try await press(Self.up, in: tree.window)
        try await press(Self.up, in: tree.window)
        try await press(Self.up, in: tree.window)
        #expect(place.value == "overview")
    }

    @Test func theArrowsStopAtEitherEnd() async throws {
        let place = Place()
        place.value = "overview"
        let tree = try await open(place)
        defer { tree.close() }

        try await press(Self.up, in: tree.window)
        #expect(place.value == "overview")
        place.value = "backups"
        try await settle(tree.window)
        try await press(Self.down, in: tree.window)
        #expect(place.value == "backups")
    }

    @Test func voiceOverHearsTheRowTheArrowsReachAsSelected() async throws {
        let place = Place()
        let tree = try await open(place)
        defer { tree.close() }

        try await press(Self.down, in: tree.window)

        let rows = Self.elements(under: tree.host).map(AccessibilityTree.Node.init).filter { $0.role == .button }
        #expect(rows.count == 4)
        #expect(rows.filter(\.isSelected).map(\.name) == ["Tags, 58"])
    }

    /// Every accessibility element under `element`, through the list's rows, which give their cells only to the
    /// informal accessibility protocol.
    private static func elements(under element: NSObject) -> [NSObject] {
        let informal = NSSelectorFromString("accessibilityAttributeValue:")
        let children =
            (element as? NSAccessibilityProtocol)?.accessibilityChildren()
            ?? (element.responds(to: informal)
                ? element.perform(informal, with: NSAccessibility.Attribute.children.rawValue)?.takeUnretainedValue()
                    as? [Any] : nil) ?? []
        return [element] + children.compactMap { $0 as? NSObject }.flatMap(elements(under:))
    }

    private static func tables(in view: NSView) -> [NSTableView] {
        (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables(in:))
    }
}
