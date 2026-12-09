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
        #expect(OwnerPages.title(of: .appsAndKeys) == "Apps and keys")
    }

    @Test func theNoteSaysWhereTheJobIsDoneToday() {
        let detail = OwnerPages.unbuiltDetail()
        #expect(detail.contains("command line"))
        #expect(!detail.contains("being built"))
    }
}
