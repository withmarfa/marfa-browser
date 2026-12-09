import Foundation
import Marfa
import Testing

@testable import BrowserCore

struct NewItemDraftTests {
    private let plant = NewItemForm(
        type: "app.plant",
        fields: [
            NewItemField(name: "species", label: "Species", kind: .text, required: true),
            NewItemField(name: "height", label: "Height", kind: .number(isWhole: false)),
        ])
    private let note = NewItemForm(type: "core.note", bodyField: "body")

    @Test func aDraftWithEveryRequiredValueHasNoProblem() {
        let draft = NewItemDraft(type: "app.plant", title: "Fern", properties: ["species": .text("Pteridium")])
        #expect(draft.problems(in: plant).isEmpty)
    }

    @Test func aRequiredFieldWithNothingOrOnlySpacesIsNamed() {
        #expect(NewItemDraft(type: "app.plant").problems(in: plant) == [.needs(label: "Species")])
        let spaces = NewItemDraft(type: "app.plant", properties: ["species": .text(" \n")])
        #expect(spaces.problems(in: plant) == [.needs(label: "Species")])
    }

    @Test func aTitleIsNeededWhereTheTypeOrTheCallerSays() {
        let empty = NewItemDraft(type: "core.note", title: "  ")
        #expect(empty.problems(in: note).isEmpty)
        #expect(empty.problems(in: note, needsTitle: true) == [.needsTitle])
        var titled = note
        titled.titleRequired = true
        #expect(empty.problems(in: titled) == [.needsTitle])
    }

    @Test func aTypeNeedsOnlyATitleWhenItHasATitleFieldAndRequiresNothingElse() {
        #expect(note.needsOnlyTitle)
        #expect(!plant.needsOnlyTitle)
        #expect(!NewItemForm(type: "app.log", titleField: nil).needsOnlyTitle)
        #expect(!NewItemForm(type: "app.memo", bodyRequired: true).needsOnlyTitle)
        #expect(!NewItemForm(type: "app.list", unsettable: ["Rows"]).needsOnlyTitle)
        var titled = note
        titled.titleRequired = true
        #expect(titled.needsOnlyTitle)
    }

    @Test func aValueThatIsNotOfItsFieldsKindIsNamed() {
        let draft = NewItemDraft(
            type: "app.plant", properties: ["species": .text("Fern"), "height": .text("tall")])
        #expect(draft.problems(in: plant) == [.invalid(label: "Height", .notANumber)])
    }

    @Test func aValueForAFieldTheTypeLacksIsNamed() {
        let draft = NewItemDraft(type: "core.note", properties: ["species": .text("Fern")])
        #expect(draft.problems(in: note) == [.notAField(name: "species")])
    }

    @Test func aRequiredFieldTheAppCannotSetIsAlwaysAProblem() {
        let form = NewItemForm(type: "app.album", unsettable: ["Tracks"])
        #expect(NewItemDraft(type: "app.album", title: "Pink Moon").problems(in: form) == [.cannotSet(label: "Tracks")])
    }

    @Test func aTitleForATypeWithNoTitleFieldIsAProblemNotDropped() {
        let form = NewItemForm(type: "app.reading", titleField: nil)
        #expect(NewItemDraft(type: "app.reading", title: "Kept").problems(in: form) == [.noTitleField])
        #expect(NewItemDraft(type: "app.reading").problems(in: form).isEmpty)
    }

    @Test func theTitleAndTheTextAreSentByteForByte() throws {
        let title = "  Cafe\u{301} "
        let body = "Line one\r\n\tcafé  \n"
        let properties = try NewItemDraft(type: "core.note", title: title, body: body).properties(in: note)
        #expect(sameBytes(string(of: properties["title"]), title))
        #expect(sameBytes(string(of: properties["body"]), body))
    }

    @Test func emptyTextAndAnEmptyTitleAreNotSent() throws {
        let properties = try NewItemDraft(type: "core.note").properties(in: note)
        #expect(properties.members.isEmpty)
    }

    @Test func eachValueIsSentAsItsKindStoresIt() throws {
        let draft = NewItemDraft(
            type: "app.plant", title: "Fern", properties: ["species": .text("Pteridium"), "height": .text("40")])
        let properties = try draft.properties(in: plant)
        #expect(properties["species"] == .string("Pteridium"))
        #expect(properties["height"] == .integer(40))
    }

    @Test func aDraftWithAProblemHasNoProperties() {
        #expect(throws: NewItemProblem.needs(label: "Species")) {
            try NewItemDraft(type: "app.plant", title: "Fern").properties(in: plant)
        }
    }

    @Test func aDraftHoldsSomethingOnlyOnceSomethingIsTypedOrChosen() {
        var draft = NewItemDraft(type: "core.note", tier: .feed)
        #expect(!draft.holdsSomething)
        draft.properties["language"] = .text("")
        #expect(!draft.holdsSomething)
        draft.tags = ["paperwork"]
        #expect(draft.holdsSomething)
        #expect(NewItemDraft(type: "core.note", title: " ").holdsSomething)
        #expect(NewItemDraft(type: "core.note", parent: "p").holdsSomething)
    }
}

@MainActor
struct RecentTypesTests {
    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "recent-types-\(UUID().uuidString)"))
    }

    @Test func theNewestTypeComesFirstOnceAndTheListIsKeptShort() throws {
        let recent = RecentTypes(defaults: try defaults(), instanceID: "a")
        for type in ["core.note", "core.task", "core.note"] { recent.made(type) }
        #expect(recent.types == ["core.note", "core.task"])
        for index in 0..<20 { recent.made("app.t\(index)") }
        #expect(recent.types.count == RecentTypes.kept)
        #expect(recent.types.first == "app.t19")
    }

    @Test func eachMarfaKeepsItsOwnList() throws {
        let defaults = try defaults()
        RecentTypes(defaults: defaults, instanceID: "a").made("core.note")
        RecentTypes(defaults: defaults, instanceID: "b").made("app.plant")
        #expect(RecentTypes(defaults: defaults, instanceID: "a").types == ["core.note"])
        #expect(RecentTypes(defaults: defaults, instanceID: "b").types == ["app.plant"])
    }
}
