import BrowserCore
import Testing

@testable import BrowserShell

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
