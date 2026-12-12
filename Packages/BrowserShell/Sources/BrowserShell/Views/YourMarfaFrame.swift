import BrowserCore
import BrowserDesign
import SwiftUI

/// A page of Your Marfa on the desk: its sections at the left, a rule, and the page of the section shown.
///
/// The list stays where it is as the page scrolls, and selecting a section goes to its page, so Back and Forward treat
/// it as they treat any other place. A page's own column, its width and its scrolling are the page's: the section's view
/// is offered all the room to the right of the list.
struct YourMarfaFrame: View {
    let model: ShellModel
    let section: YourMarfaSection
    /// Counts shown at the end of a section's row.
    ///
    /// None are passed yet: a section that has a count passes it here.
    var counts: [YourMarfaSection: Int] = [:]

    var body: some View {
        HStack(spacing: 0) {
            SectionList(
                groups: YourMarfaList.sectionGroups(model.services.panes.yourMarfaPlaces, counts: counts),
                selection: Binding(
                    get: { section },
                    set: { YourMarfaList.select($0, in: model) })
            )
            // The list sits on the page's sheet, as the design draws it, not on a sidebar's material.
            .scrollContentBackground(.hidden)
            .scaledFrame(width: PartSize.sectionList)
            Rectangle()
                .fill(DesignColor.line)
                .frame(width: Spacing.hairline)
            model.services.panes.yourMarfa(section)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The places of Your Marfa as its list shows them, and what selecting one does.
@MainActor
enum YourMarfaList {
    /// The places in the groups they belong to.
    ///
    /// The groups keep the order Your Marfa lists them in, and the places in each group keep the order the packages
    /// gave them. A group with no place is left out.
    static func grouped(_ places: [YourMarfaPlace]) -> [(group: YourMarfaGroup, places: [YourMarfaPlace])] {
        YourMarfaGroup.allCases.compactMap { group in
            let members = places.filter { $0.group == group }
            return members.isEmpty ? nil : (group: group, places: members)
        }
    }

    /// The list's groups.
    ///
    /// The overview has no heading, and a place with no symbol shows the Marfa mark.
    static func sectionGroups(
        _ places: [YourMarfaPlace], counts: [YourMarfaSection: Int] = [:]
    ) -> [SectionList<YourMarfaSection>.Group] {
        grouped(places).map { entry in
            SectionList<YourMarfaSection>.Group(
                heading: entry.group == .overview ? nil : entry.group.title,
                rows: entry.places.map { place in
                    SectionList<YourMarfaSection>.Row(
                        value: place.section,
                        title: place.title,
                        icon: place.symbol.map(SectionIcon.symbol) ?? .mark,
                        count: counts[place.section])
                })
        }
    }

    /// Goes to the page of `section`, as the list's selection does.
    static func select(_ section: YourMarfaSection, in model: ShellModel) {
        model.go(to: .yourMarfa(section))
    }
}
