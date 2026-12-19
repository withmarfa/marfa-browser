import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// What VoiceOver is given for Home, in a window that is never shown.
@MainActor @Suite struct HomeAccessibilityTests {
    @Test func eachSectionIsReadOnItsOwnUnderItsNameAndEachShowAllNamesItsSection() async throws {
        let rig = try Rig(
            world: [
                .make("l", title: "Lisbon guide", tier: .library), .make("f", title: "Morning paper", tier: .feed),
            ],
            place: .home)
        rig.model.sync()
        let tree = AccessibilityTree(
            HomeView(model: rig.model, attention: { AnyView(EmptyView()) }).environment(\.deskWidth, 1000),
            size: CGSize(width: 1000, height: 900))
        defer { tree.close() }
        let names = ["Library", "Feed", "All Items"]
        try await tree.settle { names.allSatisfy { !tree.controls(named: ShellWords.showAllIn($0)).isEmpty } }

        // Each section's rows and its Show All are inside its own container, so VoiceOver reads one section, then the
        // next, where the two side by side were read row by row across both.
        for name in names {
            let section = try #require(tree.nodes.first { $0.role == .group && $0.name == name })
            #expect(section.childText.contains(ShellWords.showAllIn(name)))
            #expect(section.childText.contains("Morning paper"), "\(name): \(section.childText)")
            let others = names.filter { $0 != name }.map(ShellWords.showAllIn)
            #expect(!others.contains { section.childText.contains($0) }, "\(name): \(section.childText)")
        }
        #expect(tree.controls(named: DesignWords.showAll.string).isEmpty, "No Show All is left without its section.")
    }
}
