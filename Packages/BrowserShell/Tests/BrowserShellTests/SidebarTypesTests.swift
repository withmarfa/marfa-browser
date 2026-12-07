import BrowserCore
import Testing

@testable import BrowserShell

@Suite struct SidebarTypesTests {
    private let types = [
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        TypeEntry(id: "core.file", label: "File", plural: "Files"),
        TypeEntry(id: "core.file.image", label: "Image", plural: "Images", parent: "core.file"),
        TypeEntry(id: "core.file.audio", label: "Audio", plural: "Audio", parent: "core.file"),
        TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
        TypeEntry(id: "core.collection", label: "Collection", plural: "Collections"),
    ]

    @Test func typesInUseAreListedMostUsedFirstWithSubtypesFolded() {
        let counts = TypeCounts.including(
            subtypes: ["core.note": 300, "core.file.image": 200, "core.file.audio": 40, "core.collection": 9],
            in: types)
        let tree = SidebarType.tree(of: types, counts: counts, leaving: "core.collection")
        #expect(tree.map(\.id) == ["core.note", "core.file"])
        #expect(tree[1].count == 240)
        #expect(tree[1].children.map(\.id) == ["core.file.image", "core.file.audio"])
    }

    @Test func aTypeWithNoItemsIsLeftOut() {
        let tree = SidebarType.tree(of: types, counts: ["core.note": 3], leaving: nil)
        #expect(tree.map(\.id) == ["core.note"])
    }

    @Test func withNoCountsEveryTypeIsListedInTheCatalogsOrder() {
        let tree = SidebarType.tree(of: types, counts: nil, leaving: "core.collection")
        #expect(tree.map(\.id) == ["core.note", "core.file", "core.task"])
        #expect(tree.allSatisfy { $0.count == nil })
    }
}

@Suite struct NewMenuTypesTests {
    private func type(_ id: String, _ label: String, creatable: Bool = true) -> TypeEntry {
        TypeEntry(id: id, label: label, plural: label + "s", creatable: creatable)
    }

    @Test func theMostMadeTypesComeFirstAndTheRestGoUnderOther() {
        let types = (1...10).map { type("core.t\($0)", "T\($0)") }
        let menu = NewMenuTypes(types: types, counts: ["core.t10": 50, "core.t9": 20, "core.t3": 20])
        #expect(menu.listed.count == NewMenuTypes.mostListed)
        #expect(menu.listed.prefix(3).map(\.id) == ["core.t10", "core.t3", "core.t9"])
        #expect(menu.listed.count + menu.other.count == 10)
        #expect(menu.other.map(\.id) == ["core.t7", "core.t8"])
    }

    @Test func withNoCountsTheCatalogsOrderStands() {
        let types = (1...10).map { type("core.t\($0)", "T\($0)") }
        let menu = NewMenuTypes(types: types, counts: nil)
        #expect(menu.listed.map(\.id) == (1...8).map { "core.t\($0)" })
        #expect(menu.other.map(\.id) == ["core.t9", "core.t10"])
    }

    @Test func aTypeThePersonCannotMakeIsNotOffered() {
        let menu = NewMenuTypes(types: [type("core.a", "A"), type("core.b", "B", creatable: false)], counts: nil)
        #expect(menu.listed.map(\.id) == ["core.a"])
    }

    @Test func twoTypesOfOneNameAreToldApartByTheirPlugin() {
        let menu = NewMenuTypes(
            types: [type("core.task", "Task"), type("todoist.task", "Task"), type("core.note", "Note")], counts: nil)
        #expect(menu.listed.map(\.name) == ["Task (Marfa)", "Task (Todoist)", "Note"])
    }

    @Test func aTypeListedAtTheTopIsNotInOtherToo() {
        let types = (1...10).map { type("core.t\($0)", "T\($0)") } + [type("core.t1", "T1")]
        let menu = NewMenuTypes(types: types, counts: nil)
        #expect(Set(menu.listed.map(\.id)).isDisjoint(with: menu.other.map(\.id)))
        #expect(menu.listed.count + menu.other.count == 10)
    }

    @Test func twoPluginsOfOneNameAreToldApartByEach() {
        let menu = NewMenuTypes(types: [type("todoist.task", "Task"), type("things.task", "Task")], counts: nil)
        #expect(menu.listed.map(\.name) == ["Task (Todoist)", "Task (Things)"])
    }
}

@Suite struct SidebarHighlightTests {
    @Test func aTypeTabOnAllItemsHighlightsTheTypesRow() {
        #expect(SidebarView.highlighted(place: .allItems, narrowedTo: "core.task") == .type("core.task"))
        #expect(SidebarView.highlighted(place: .allItems, narrowedTo: nil) == .allItems)
        #expect(SidebarView.highlighted(place: .tag("a"), narrowedTo: "core.task") == .tag("a"))
    }
}
