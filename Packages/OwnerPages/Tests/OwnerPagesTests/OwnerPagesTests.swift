import BrowserCore
import Testing

@testable import OwnerPages

struct OwnerPagesTests {
    @Test func everySectionIsListedOnce() {
        #expect(Set(OwnerPages.sections).count == OwnerPages.sections.count)
    }

    @Test func everySectionIsNamedByATitleNotItsIdentifier() {
        for section in OwnerPages.sections + [YourMarfaSection(rawValue: "other")] {
            let title = OwnerPages.title(of: section)
            #expect(!title.isEmpty)
            #expect(title != section.rawValue)
        }
    }
}

@MainActor
struct OverviewUsageTests {
    @Test func usageShowsOnlyOnceItHasAFigureOrAReason() {
        let none = OverviewPage.figures(usage: nil, items: nil)
        #expect(none.isEmpty)
        #expect(!OverviewPage.showsUsage(figures: none, failed: false), "Still reading, so no empty heading.")
        #expect(OverviewPage.showsUsage(figures: none, failed: true), "A failed read says why.")
        #expect(OverviewPage.showsUsage(figures: OverviewPage.figures(usage: nil, items: 3), failed: false))
    }
}
