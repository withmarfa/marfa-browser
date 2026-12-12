import BrowserCore
import BrowserDesign
import Testing

@testable import BrowserShell

@MainActor
@Suite struct YourMarfaFrameTests {
    /// One place in each of the five groups, given out of order.
    private static let places: [YourMarfaPlace] = [
        YourMarfaPlace(.backups, title: "Backups", group: .howItRuns, symbol: "externaldrive"),
        YourMarfaPlace(.overview, title: "Overview", group: .overview, symbol: nil),
        YourMarfaPlace(.keys, title: "Keys", group: .whoGetsIn, symbol: "key"),
        YourMarfaPlace(.types, title: "Types", group: .whatItHolds, symbol: "cube"),
        YourMarfaPlace(.hosts, title: "Hosts", group: .whatConnects, symbol: "server.rack"),
        YourMarfaPlace(.tags, title: "Tags", group: .whatItHolds, symbol: "tag"),
    ]

    @Test func placesComeOutInTheFiveGroupsInOrder() {
        let grouped = YourMarfaList.grouped(Self.places)
        #expect(grouped.map(\.group) == [.overview, .whatItHolds, .whatConnects, .whoGetsIn, .howItRuns])
        #expect(
            grouped.map { $0.places.map(\.section) }
                == [[.overview], [.types, .tags], [.hosts], [.keys], [.backups]])
    }

    @Test func aGroupWithNoPlaceIsLeftOut() {
        let grouped = YourMarfaList.grouped(Self.places.filter { $0.group != .whatConnects })
        #expect(grouped.map(\.group) == [.overview, .whatItHolds, .whoGetsIn, .howItRuns])
    }

    @Test func theOverviewHasNoHeadingAndTheMarkAndOtherGroupsHeadings() {
        let groups = YourMarfaList.sectionGroups(Self.places)
        let headings = [
            nil,
            YourMarfaGroup.whatItHolds.title,
            YourMarfaGroup.whatConnects.title,
            YourMarfaGroup.whoGetsIn.title,
            YourMarfaGroup.howItRuns.title,
        ]
        #expect(groups.map(\.heading) == headings)
        #expect(groups.first?.rows.first?.icon == .mark)
        #expect(groups[1].rows.first?.icon == .symbol("cube"))
    }

    @Test func selectingARowGoesToItsPageAndBackReturns() throws {
        let rig = try Rig(place: .home, panes: PaneProviders(yourMarfaPlaces: Self.places))
        YourMarfaList.select(.types, in: rig.model)
        #expect(rig.model.place == .yourMarfa(.types))
        YourMarfaList.select(.keys, in: rig.model)
        #expect(rig.model.place == .yourMarfa(.keys))
        rig.model.back()
        #expect(rig.model.place == .yourMarfa(.types))
    }
}
