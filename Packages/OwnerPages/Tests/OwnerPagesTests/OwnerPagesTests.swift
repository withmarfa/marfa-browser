import Testing

@testable import OwnerPages

struct OwnerPagesTests {
    @Test func everySectionIsListedOnce() {
        #expect(Set(OwnerPages.sections).count == OwnerPages.sections.count)
    }
}
