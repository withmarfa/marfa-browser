import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct PropertyEditTests {
    @MainActor private struct Rig {
        let backend = FakeBackend()
        /// It waits as long as a slow run can need, so a save fails for the reason the test gives.
        let unsaved = UnsavedText(timeout: .seconds(120))
        let model: PropertyEditModel
        let saved = Counter()

        init() {
            let calendar = Calendar(identifier: .gregorian)
            let locale = Locale(identifier: "en_GB")
            model = PropertyEditModel(
                editing: backend, unsaved: unsaved,
                setAside: SetAsideChanges(editing: backend, unsaved: unsaved, calendar: calendar, locale: locale),
                calendar: calendar, locale: locale)
        }

        func open(
            _ name: String = "place", kind: PropertyKind = .text, required: Bool = false,
            value: JSONValue? = .string("Lisbon"),
            version: Int64 = 3, item: String = "a"
        ) async {
            let saved = saved
            await model.begin(
                itemID: item, itemType: "core.note", itemName: item == "a" ? "Trip" : "Notes", name: name,
                label: name.capitalized,
                field: PropertyField(kind: kind, required: required), value: value, version: version,
                words: { $0?.string }, saved: { saved.count += 1 })
        }
    }

    @MainActor final class Counter {
        var count = 0
    }

    @Test func aChangedValueIsWrittenAtTheVersionOpenedAndTheControlCloses() async {
        let rig = Rig()
        await rig.open()
        rig.model.set(.text("Porto"))
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.count == 1)
        #expect(rig.backend.propertiesSet.first?.name == "place")
        #expect(rig.backend.propertiesSet.first?.value == .string("Porto"))
        #expect(rig.backend.propertiesSet.first?.version == 3)
        #expect(rig.model.draft == nil)
        #expect(rig.saved.count == 1)
    }

    @Test func aControlLeftAsItStartedWritesNothing() async {
        let rig = Rig()
        await rig.open()
        #expect(await rig.model.commit() == .nothingToSave)
        #expect(rig.backend.propertiesSet.isEmpty)
        #expect(rig.model.draft == nil)
    }

    @Test func freeTextWithLineBreaksComesBackByteForByteAndWritesNothingUnchanged() async throws {
        let text = "First line\n\nSecond line, \u{201C}quoted\u{201D}\n  indented\n"
        let rig = Rig()
        await rig.open("description", value: .string(text))
        let held = try #require(rig.model.draft?.entry)
        guard case .text(let shown) = held else {
            Issue.record("A text property did not open as text")
            return
        }
        #expect(shown.utf8.elementsEqual(text.utf8))
        #expect(await rig.model.commit() == .nothingToSave)
        #expect(await rig.model.flush() == .nothingToSave)
        #expect(rig.backend.propertiesSet.isEmpty)
        let written = try PropertyKind.text.value(for: .text(text))
        #expect(written?.string?.utf8.elementsEqual(text.utf8) == true)
    }

    @Test func aChangeToFreeTextWithLineBreaksIsWrittenAsTyped() async throws {
        let rig = Rig()
        await rig.open("description", value: .string("One\nTwo"))
        rig.model.set(.text("One\nTwo\nThree"))
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.first?.value?.string?.utf8.elementsEqual("One\nTwo\nThree".utf8) == true)
    }

    @Test func escapeKeepsNothingAndWritesNothing() async {
        let rig = Rig()
        await rig.open()
        rig.model.set(.text("Porto"))
        rig.model.cancel()
        #expect(rig.model.draft == nil)
        #expect(await rig.unsaved.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.propertiesSet.isEmpty)
        #expect(rig.unsaved.count == 0)
    }

    @Test func aRequiredPropertyCannotBeCleared() async {
        let rig = Rig()
        await rig.open(required: true)
        rig.model.set(.text("  "))
        guard case .failed = await rig.model.commit() else {
            Issue.record("A required property was cleared")
            return
        }
        #expect(await rig.model.clear() != .kept)
        #expect(rig.backend.propertiesSet.isEmpty)
        #expect(rig.model.problem != nil)
        #expect(rig.model.draft != nil)
    }

    @Test func aPropertyThatIsNotRequiredIsClearedByNothing() async {
        let rig = Rig()
        await rig.open()
        #expect(await rig.model.clear() == .kept)
        #expect(rig.backend.propertiesSet.count == 1)
        #expect(rig.backend.propertiesSet.first?.value == nil)
    }

    @Test func aNewerVersionIsNotOverwrittenAndTheNewValueIsSaid() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .newer(value: .string("Faro"), version: 6)
        await rig.open()
        rig.model.set(.text("Porto"))
        guard case .failed(let reason) = await rig.model.commit() else {
            Issue.record("A newer version was written over")
            return
        }
        #expect(reason.contains("Faro"))
        #expect(rig.model.problem == reason)
        #expect(rig.model.draft?.entry == .text("Porto"))
        #expect(rig.model.draft?.version == 6)
        // Choosing to replace it writes at the version now held.
        rig.backend.propertyAnswer = .saved
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.last?.version == 6)
    }

    @Test func aFailedSaveKeepsWhatWasTypedAndSaysWhy() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .refused(reason: "The Marfa cannot be reached.")
        await rig.open()
        rig.model.set(.text("Porto"))
        guard case .failed = await rig.model.commit() else {
            Issue.record("A refused save was reported as kept")
            return
        }
        #expect(rig.model.draft?.entry == .text("Porto"))
        #expect(rig.model.problem?.contains("The Marfa cannot be reached.") == true)
        #expect(rig.saved.count == 0)
    }

    @Test func aValueThatIsNotOfTheKindIsRefusedBeforeAnythingIsSent() async {
        let rig = Rig()
        await rig.open("pages", kind: .number(isWhole: true), value: .integer(10))
        rig.model.set(.text("many"))
        guard case .failed = await rig.model.commit() else {
            Issue.record("Words were taken for a number")
            return
        }
        #expect(rig.backend.propertiesSet.isEmpty)
        #expect(rig.model.draft?.entry == .text("many"))
    }

    @Test func aQuitOrCloseSavesWhatIsOpen() async {
        let rig = Rig()
        await rig.open()
        rig.model.set(.text("Porto"))
        #expect(rig.unsaved.count == 1)
        let report = await rig.unsaved.flushAll(reportShown: true)
        #expect(report.canProceed)
        #expect(rig.backend.propertiesSet.first?.value == .string("Porto"))
        #expect(rig.unsaved.count == 0)
    }

    @Test func aQuitIsHeldBackWhenTheValueCannotBeSaved() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await rig.open()
        rig.model.set(.text("Porto"))
        let report = await rig.unsaved.flushAll(reportShown: true)
        #expect(!report.canProceed)
        #expect(report.failures.first?.name == "Place in “Trip”")
        #expect(rig.model.draft?.entry == .text("Porto"))
    }

    @Test func openingAnotherPropertySavesTheOpenOne() async {
        let rig = Rig()
        await rig.open()
        rig.model.set(.text("Porto"))
        await rig.open("author", value: .string("Ana"))
        #expect(rig.backend.propertiesSet.first?.name == "place")
        #expect(rig.model.draft?.name == "author")
        #expect(rig.unsaved.count == 1)
    }

    @Test func anotherPropertyDoesNotOpenWhileTheOpenOneCannotBeSaved() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await rig.open()
        rig.model.set(.text("Porto"))
        await rig.open("author", value: .string("Ana"))
        #expect(rig.model.draft?.name == "place")
    }

    /// The page that made the model can go before the value is kept: a quit then still writes it.
    @Test func aValueTypedOnAPageThatWentIsStillWrittenByAFlush() async {
        let backend = FakeBackend()
        let unsaved = UnsavedText()
        weak var gone: PropertyEditModel?
        do {
            let model = PropertyEditModel(
                editing: backend, unsaved: unsaved, setAside: SetAsideChanges(editing: backend, unsaved: unsaved))
            gone = model
            await model.begin(
                itemID: "a", itemType: "core.note", itemName: "Trip", name: "place", label: "Place",
                field: PropertyField(kind: .text),
                value: .string("Lisbon"), version: 3, words: { $0?.string }, saved: {})
            model.set(.text("Porto"))
        }
        let report = await unsaved.flushAll(reportShown: true)
        #expect(report.canProceed)
        #expect(backend.propertiesSet.first?.value == .string("Porto"))
        #expect(unsaved.count == 0)
        #expect(gone == nil)
    }

    @Test func leavingThePageSavesWhatIsOpen() async {
        let rig = Rig()
        await rig.open()
        rig.model.set(.text("Porto"))
        await rig.model.leave()
        #expect(rig.backend.propertiesSet.first?.value == .string("Porto"))
        #expect(rig.model.draft == nil)
        #expect(rig.unsaved.count == 0)
    }

    /// After a conflict, the value the item held when the control opened is a change again.
    @Test func afterAConflictTypingBackTheOriginalValueWritesIt() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .newer(value: .string("Faro"), version: 6)
        await rig.open()
        rig.model.set(.text("Porto"))
        _ = await rig.model.commit()
        rig.backend.propertyAnswer = .saved
        rig.model.set(.text("Lisbon"))
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.last?.value == .string("Lisbon"))
        #expect(rig.backend.propertiesSet.last?.version == 6)
    }

    /// The version moved, but not the property: the change is written at the new version without asking.
    @Test func aVersionMovedForAnotherReasonIsWrittenAgainWithoutAsking() async {
        let rig = Rig()
        rig.backend.propertyAnswers = [.newer(value: .string("Lisbon"), version: 6), .saved]
        await rig.open()
        rig.model.set(.text("Porto"))
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.map(\.version) == [3, 6])
        #expect(rig.model.problem == nil)
        #expect(rig.model.draft == nil)
    }

    /// A failed value on one item does not stop another item's property opening; it stays to be got back.
    @Test func aFailedValueOnOneItemIsSetAsideAndAnotherItemStillOpens() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await rig.open(item: "a")
        rig.model.set(.text("Porto"))
        await rig.open("author", value: .string("Ana"), item: "b")
        #expect(rig.model.draft?.itemID == "b")
        #expect(rig.model.setAside.items.count == 1)
        #expect(rig.model.setAside.items.first?.draft.itemID == "a")
        #expect(rig.model.setAside.items.first?.draft.entry == .text("Porto"))
        #expect(rig.model.setAside.items.first?.problem.contains("No.") == true)
        #expect(rig.unsaved.count == 2)
        let report = await rig.unsaved.flushAll(reportShown: true)
        #expect(report.failures.count == 1)
        #expect(report.failures.first?.name.contains("Trip") == true)
        rig.backend.propertyAnswer = .saved
        let aside = rig.model.setAside.items[0]
        #expect(await rig.model.setAside.retry(aside.id) == .kept)
        #expect(rig.model.setAside.items.isEmpty)
        #expect(rig.backend.propertiesSet.last?.value == .string("Porto"))
    }

    /// A pop-up or a switch has no Return, so its conflict names Send Again; a typed control's names Return.
    @Test func eachControlsConflictSaysHowToSendAgain() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .newer(value: .bool(true), version: 6)
        await rig.open("indoors", kind: .boolean, value: .bool(false))
        rig.model.set(.flag(true))
        _ = await rig.model.commit()
        #expect(rig.model.problem == ShellWords.changedElsewhere(nil, how: .chosen))
        rig.model.cancel()
        rig.backend.propertyAnswer = .newer(value: .string("Faro"), version: 6)
        await rig.open()
        rig.model.set(.text("Porto"))
        _ = await rig.model.commit()
        #expect(rig.model.problem == ShellWords.changedElsewhere("Faro", how: .typed))
    }

    @Test func aDayStaysADayThroughTheControl() async {
        let rig = Rig()
        await rig.open("due_at", kind: .dateTime, value: .string("2026-12-10"))
        #expect(rig.model.draft?.entry.hasTime == false)
    }

    @Test func aSwitchWritesABoolean() async {
        let rig = Rig()
        await rig.open("indoors", kind: .boolean, value: .bool(false))
        rig.model.set(.flag(true))
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.first?.value == .bool(true))
    }

    /// An empty date shows today; Return writes today, because the property held nothing.
    @Test func anEmptyDateTakesTheDayItShowsOnReturn() async {
        let rig = Rig()
        await rig.open("due", kind: .date, value: nil)
        #expect(await rig.model.commit() == .kept)
        let today = ItemDate.day(.now, calendar: Calendar(identifier: .gregorian))
        #expect(rig.backend.propertiesSet.first?.value == .string(today))
    }

    @Test func anEmptySwitchSetToNoWritesFalse() async {
        let rig = Rig()
        await rig.open("indoors", kind: .boolean, value: nil)
        rig.model.set(.flag(false))
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.first?.value == .bool(false))
    }

    /// An empty control opened and left untouched writes nothing, though it shows a value of its own.
    @Test func anEmptyControlLeftUntouchedWritesNothing() async {
        let rig = Rig()
        await rig.open("due", kind: .date, value: nil)
        await rig.model.leave()
        await rig.open("indoors", kind: .boolean, value: nil)
        #expect(await rig.unsaved.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.propertiesSet.isEmpty)
    }

    /// Every rewrite met a newer version that left the property as it was: nothing changed it elsewhere.
    @Test func anItemThatKeptChangingSaysSoAndNotThatThePropertyChanged() async {
        let rig = Rig()
        rig.backend.propertyAnswer = .newer(value: .string("Lisbon"), version: 9)
        await rig.open()
        rig.model.set(.text("Porto"))
        guard case .failed(let reason) = await rig.model.commit() else {
            Issue.record("A save that never landed was reported as kept")
            return
        }
        #expect(rig.backend.propertiesSet.count == 4)
        #expect(!reason.contains("Changed elsewhere"))
        #expect(rig.model.problem?.contains("Changed elsewhere") == false)
        #expect(rig.model.draft?.entry == .text("Porto"))
    }

    /// Escape during a save, then another property: the old save's answer never reaches the new control.
    @Test func aSaveLeftByEscapeDoesNotTouchTheNextProperty() async throws {
        let rig = Rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.holdNextProperty = gate
        // The held save answers last, so the second save takes the first answer.
        rig.backend.propertyAnswers = [.saved, .newer(value: .string("Faro"), version: 6)]
        await rig.open()
        rig.model.set(.text("Porto"))
        let first = Task { await rig.model.commit() }
        try await reach { rig.backend.propertiesSet.count == 1 }
        rig.model.cancel()
        await rig.open("author", value: .string("Ana"), version: 9)
        rig.model.set(.text("Ben"))
        let second = Task { await rig.model.commit() }
        try await reach { rig.backend.propertiesSet.count == 2 }
        open.yield()
        open.finish()
        _ = await first.value
        #expect(await second.value == .kept)
        #expect(rig.backend.propertiesSet.last?.name == "author")
        #expect(rig.backend.propertiesSet.last?.value == .string("Ben"))
        #expect(rig.backend.propertiesSet.last?.version == 9)
        #expect(rig.model.problem == nil)
    }

    @Test func aStaleSaveDoesNotGiveTheNewDraftItsVersionOrProblem() async throws {
        let rig = Rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.holdNextProperty = gate
        rig.backend.propertyAnswers = [.newer(value: .string("Faro"), version: 6)]
        await rig.open()
        rig.model.set(.text("Porto"))
        let first = Task { await rig.model.commit() }
        try await reach { rig.backend.propertiesSet.count == 1 }
        rig.model.cancel()
        await rig.open("author", value: .string("Ana"), version: 9)
        rig.model.set(.text("Ben"))
        open.yield()
        open.finish()
        _ = await first.value
        #expect(rig.model.draft?.name == "author")
        #expect(rig.model.draft?.version == 9)
        #expect(rig.model.draft?.entry == .text("Ben"))
        #expect(rig.model.problem == nil)
    }

    @Test func aChoiceWritesItsWord() async {
        let rig = Rig()
        let choices = [PropertyChoice(value: "low"), PropertyChoice(value: "high")]
        await rig.open("priority", kind: .choice(choices), value: .string("low"))
        rig.model.set(.text("high"))
        #expect(await rig.model.commit() == .kept)
        #expect(rig.backend.propertiesSet.first?.value == .string("high"))
    }
}

@MainActor
struct PropertyRowsTests {
    private let locale = Locale(identifier: "en_GB")
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private func property(_ name: String, _ kind: PropertyKind? = .text, links: [String: PropertyLink] = [:])
        -> TypeProperty
    {
        TypeProperty(
            name: name, label: name.capitalized, change: kind.map { PropertyField(kind: $0) },
            entryLinks: links)
    }

    private func rows(
        _ properties: [TypeProperty], _ values: JSONObject, lineage: [String] = ["core.event"]
    ) -> [ItemProperties.Row] {
        ItemProperties.rows(
            of: properties, lineage: lineage, values: values, calendar: calendar, locale: locale)
    }

    @Test func aTypeWithNoListOfItsOwnShowsEveryFieldItDeclaresInOrder() {
        let event = [
            property("starts_at", .dateTime), property("ends_at", .dateTime), property("place"),
            property("status", .choice([PropertyChoice(value: "tentative"), PropertyChoice(value: "confirmed")])),
            property("attendees", nil),
        ]
        let shown = rows(event, ["place": .string("Café"), "status": .string("tentative")])
        #expect(shown.map(\.name) == ["starts_at", "ends_at", "place", "status", "attendees"])
        #expect(shown.map(\.text) == [nil, nil, "Café", "Tentative", nil])
        #expect(shown.prefix(4).allSatisfy { $0.field != nil })
        #expect(shown.last?.field == nil)
    }

    @Test func aFieldWithNoValueStillHasARowSoShowEmptyPropertiesCanListIt() {
        let shown = rows([property("place"), property("attendees", nil)], [:])
        #expect(shown.map(\.name) == ["place", "attendees"])
        #expect(shown.allSatisfy { $0.text == nil })
    }

    @Test func aListOfEntriesIsShownOneRowEachAndNotChanged() {
        let emails: JSONValue = .array([
            .object(["value": .string("a@b.co"), "label": .string("work")]),
            .object(["value": .string("c@d.co")]),
        ])
        let shown = rows([property("emails", nil, links: ["value": .email])], ["emails": emails])
        #expect(shown.map(\.text) == ["a@b.co", "c@d.co"])
        #expect(shown.first?.note == "work")
        #expect(shown.allSatisfy { $0.field == nil })
    }

    @Test func aListOfEntriesOfOtherMembersIsShownAsItsWords() {
        let attendees: JSONValue = .array([.object(["name": .string("Tomas"), "reply": .string("accepted")])])
        let shown = rows([property("attendees", nil)], ["attendees": attendees])
        #expect(shown.map(\.text) == ["Tomas, accepted"])
    }

    @Test func anEmailAddressIsAMailLinkAndAWebAddressOpens() {
        let emails: JSONValue = .array([.object(["value": .string("a@b.co")])])
        let mail = rows([property("emails", nil, links: ["value": .email])], ["emails": emails])
        #expect(mail.first?.link?.absoluteString == "mailto:a@b.co")
        let web = rows([property("url", .url)], ["url": .string("https://example.com/path/")])
        #expect(web.first?.text == "example.com/path")
        #expect(web.first?.link?.absoluteString == "https://example.com/path/")
        let own = rows([property("email", .email)], ["email": .string("me@example.com")])
        #expect(own.first?.link?.absoluteString == "mailto:me@example.com")
    }

    @Test func aValueThatIsNotAnAddressMakesNoLink() {
        #expect(rows([property("url", .url)], ["url": .string("not an address")]).first?.link == nil)
        #expect(rows([property("email", .email)], ["email": .string("a b")]).first?.link == nil)
    }

    @Test func numbersAndSwitchesAreShownReadOnlyWhereTheTypeLetsTheKindChange() {
        let shown = rows(
            [property("duration", nil), property("all_day", nil)], ["duration": .integer(3600), "all_day": .bool(true)])
        #expect(shown.map(\.text) == ["3600", ShellWords.yes.string])
    }

    @Test func aFilesOwnFactsAndLocationAreLeftToTheFactsAbove() {
        let file = [property("size_bytes", nil), property("blob_ref"), property("mime_type")]
        let held: JSONObject = ["size_bytes": .integer(5), "blob_ref": .string("abc"), "mime_type": .string("a/b")]
        let shown = rows(file, held, lineage: ["core.file"])
        #expect(shown.map(\.name) == ["mime_type"])
    }

    @Test func aDateOfADayHasNoTimeAndOneWithATimeHasIt() {
        let due = [property("due_at", .dateTime)]
        let day = rows(due, ["due_at": .string("2026-03-04")], lineage: ["core.task"])
        let time = rows(due, ["due_at": .string("2026-03-04T09:30:00Z")], lineage: ["core.task"])
        #expect(day.first?.text?.contains(":") == false)
        #expect(time.first?.text?.contains("09:30") == true)
    }

    @Test func freeTextWithLineFeedsIsChangedAndOneWithACarriageReturnOnlyShown() {
        let notes = [property("description")]
        #expect(rows(notes, ["description": .string("a\nb\n")]).first?.field != nil)
        #expect(rows(notes, ["description": .string("a\r\nb")]).first?.field == nil)
        #expect(rows(notes, ["description": .string("a\rb")]).first?.field == nil)
        #expect(rows(notes, ["description": .string("a\rb")]).first?.text == "a\rb")
    }

    @Test func aFilesKindIsShownAndNotChanged() {
        let shown = rows([property("mime_type")], ["mime_type": .string("image/png")], lineage: ["core.file"])
        #expect(shown.first?.text == "image/png")
        #expect(shown.first?.field == nil)
        #expect(rows([property("mime_type")], [:], lineage: ["core.file"]).first?.field == nil)
    }

    @Test func anAddressJoinsItsMembersInTheOrderTheCatalogListsThem() {
        let members = ["street_address", "locality", "region", "postal_code", "country"]
        let addresses = TypeProperty(name: "addresses", label: "Addresses", entryMembers: members)
        let stored: JSONValue = .array([
            .object([
                "country": .string("PT"), "label": .string("home"), "postal_code": .string("2710"),
                "other": .string("Flat 2"), "locality": .string("Sintra"), "street_address": .string("1 Rua"),
            ])
        ])
        let shown = rows([addresses], ["addresses": stored])
        #expect(shown.map(\.text) == ["1 Rua, Sintra, 2710, PT, Flat 2"])
        #expect(shown.first?.note == "home")
    }

    @Test func aTypeTheCatalogDoesNotListShowsItsStoredValuesReadOnlyUnderTheirNames() {
        let held: JSONObject = [
            "title": .string("Hello"), "body": .string("Text"), "starts_at": .string("2026-06-14"),
            "seats": .integer(4), "tags_seen": .array([.string("a"), .string("b")]),
        ]
        let shown = rows(ItemProperties.stored(held), held, lineage: ["app.thing"])
        #expect(shown.map(\.label) == ["starts_at", "seats", "tags_seen"])
        #expect(shown.map(\.text) == ["2026-06-14", "4", "a, b"])
        #expect(shown.allSatisfy { $0.field == nil })
    }

    @Test func anItemOfAnUnlistedTypeIsReadWhole() {
        let types = TypeNames([TypeEntry(id: "core.event", label: "Event", plural: "Events")])
        #expect(ItemProperties.names(for: "app.thing", lineage: ["app.thing"], in: types) == [ItemDetail.everyProperty])
        #expect(ItemProperties.names(for: "core.event", lineage: ["core.event"], in: types).isEmpty)
    }

    @Test func aStatusAndAPriorityUseTheirOwnWords() {
        #expect(ItemProperties.choiceWords("in_progress", of: "status") == DesignWords.statusInProgress.string)
        #expect(ItemProperties.choiceWords("high", of: "priority") == ShellWords.high.string)
        #expect(ItemProperties.choiceWords("not_sure", of: "precision") == "Not Sure")
    }
}

@MainActor
struct TagPickerTests {
    private func model(
        have: [String] = [], use: [TagUse] = [], answer: String? = nil, log: Log = Log(),
        unsaved: UnsavedText = UnsavedText()
    ) -> TagPickerModel {
        TagPickerModel(
            itemID: "a", have: have, use: use, unsaved: unsaved,
            setTag: { tag, on in
                log.calls.append("\(on ? "+" : "-")\(tag)")
                return answer
            })
    }

    @MainActor final class Log {
        var calls: [String] = []
    }

    private let use = [
        TagUse(name: "travel", count: 61), TagUse(name: "reading", count: 44), TagUse(name: "lisbon-2027", count: 23),
        TagUse(name: ItemDetail.favouriteTag, count: 9),
    ]

    private func names(_ model: TagPickerModel) -> [String] {
        model.rows.compactMap { row in
            if case .tag(let name, _, _) = row.kind { name } else { nil }
        }
    }

    @Test func theItemsTagsComeFirstThenTheMostUsed() {
        let model = model(have: ["lisbon-2027"], use: use)
        #expect(names(model) == ["lisbon-2027", "travel", "reading"])
    }

    @Test func theFavouriteTagIsNeverOffered() {
        let model = model(have: [ItemDetail.favouriteTag], use: use)
        #expect(!names(model).contains(ItemDetail.favouriteTag))
        model.query = ItemDetail.favouriteTag
        #expect(model.rows.isEmpty)
    }

    @Test func typingNarrowsTheTagsAndOffersANewOne() {
        let model = model(use: use)
        model.query = "rea"
        #expect(names(model) == ["reading"])
        #expect(model.rows.last?.kind == .new(name: "rea"))
        model.query = "ding"
        #expect(names(model).isEmpty)
        model.query = "reading"
        #expect(model.rows.allSatisfy { if case .new = $0.kind { false } else { true } })
    }

    @Test func aLongListIsCutWithShowAllTags() async throws {
        let many = (0..<20).map { TagUse(name: "tag-\($0)", count: 20 - $0) }
        let model = model(use: many)
        #expect(names(model).count == TagPickerModel.shownAtFirst)
        let last = try #require(model.rows.last)
        #expect(last.kind == .showAll)
        await model.choose(last)
        #expect(names(model).count == 20)
    }

    @Test func choosingATagTheItemLacksAddsIt() async {
        let log = Log()
        let model = model(use: use, log: log)
        let row = TagPickerRow(id: "travel", kind: .tag(name: "travel", count: 61, mark: .off))
        await model.choose(row)
        #expect(log.calls == ["+travel"])
        #expect(model.have == ["travel"])
        #expect(model.rows.first?.kind == .tag(name: "travel", count: 62, mark: .on))
    }

    @Test func choosingATagTheItemHasTakesItOff() async {
        let log = Log()
        let model = model(have: ["travel"], use: use, log: log)
        let row = TagPickerRow(id: "travel", kind: .tag(name: "travel", count: 61, mark: .on))
        await model.choose(row)
        #expect(log.calls == ["-travel"])
        #expect(model.have.isEmpty)
    }

    @Test func aNewTagIsMadeAndAdded() async throws {
        let log = Log()
        let model = model(use: use, log: log)
        model.query = "  azulejos "
        let row = try #require(model.rows.last)
        #expect(row.kind == .new(name: "azulejos"))
        await model.choose(row)
        #expect(log.calls == ["+azulejos"])
        #expect(model.query == "")
        #expect(model.have == ["azulejos"])
    }

    /// With nothing typed, no row is highlighted, and Return does what Done does: it adds no tag.
    @Test func returnWithNothingTypedFinishesAndAddsNoTag() async {
        let log = Log()
        let model = model(have: ["lisbon-2027"], use: use, log: log)
        #expect(model.highlighted == nil)
        var finished = 0
        await model.returnKey { finished += 1 }
        model.query = "   "
        await model.returnKey { finished += 1 }
        #expect(finished == 2)
        #expect(log.calls.isEmpty)
    }

    @Test func returnWithWordsTypedChoosesTheFirstTagTheItemLacksElseTheNewTag() async {
        let log = Log()
        let model = model(have: ["lisbon-2027"], use: use, log: log)
        var finished = false
        model.query = "tr"
        await model.returnKey { finished = true }
        #expect(log.calls == ["+travel"])
        model.query = "azu"
        await model.returnKey { finished = true }
        #expect(log.calls == ["+travel", "+azu"])
        #expect(!finished)
    }

    /// Words that make no tag and match none leave Return doing nothing, so the picker stays to show why.
    @Test func returnOnARefusedNameDoesNothing() async {
        let log = Log()
        let model = model(use: use, log: log)
        model.query = " .. "
        var finished = false
        await model.returnKey { finished = true }
        #expect(model.nameProblem != nil)
        #expect(!finished)
        #expect(log.calls.isEmpty)
    }

    @Test func theArrowsMoveTheHighlightThatReturnChooses() async {
        let log = Log()
        let model = model(use: use, log: log)
        #expect(model.highlighted == nil)
        model.move(1)
        #expect(model.highlighted == "travel")
        model.move(1)
        #expect(model.highlighted == "reading")
        model.move(-1)
        model.move(-1)
        #expect(model.highlighted == "travel")
        var finished = false
        await model.returnKey { finished = true }
        #expect(log.calls == ["+travel"])
        #expect(!finished)
    }

    @Test func aFailedChangeIsSaidAndNothingIsShownAsDone() async {
        let model = model(use: use, answer: "The Marfa cannot be reached.")
        await model.choose(TagPickerRow(id: "travel", kind: .tag(name: "travel", count: 61, mark: .off)))
        #expect(model.have.isEmpty)
        #expect(model.problem?.contains("The Marfa cannot be reached.") == true)
    }

    /// What is typed is a search: a quit makes no tag of it.
    @Test func aNameTypedIsNotMadeByAQuit() async {
        let unsaved = UnsavedText()
        let log = Log()
        let model = model(use: use, log: log, unsaved: unsaved)
        model.query = "azulejos"
        #expect(unsaved.count == 0)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        #expect(log.calls.isEmpty)
        #expect(model.query == "azulejos")
    }

    @Test func aTagTooLongForMarfaIsNotOfferedAndSaysWhy() {
        let model = model(use: use)
        model.query = String(repeating: "a", count: TagName.longest + 1)
        #expect(model.rows.isEmpty)
        #expect(model.nameProblem == ShellWords.tagProblem(.tooLong))
    }

    /// Marfa counts a tag's length in Unicode scalars: an accent typed apart is a scalar of its own.
    @Test func aTagsLengthIsCountedInUnicodeScalars() {
        let model = model(use: use)
        let decomposed = String(repeating: "e\u{301}", count: 64)
        #expect(decomposed.count == 64)
        model.query = decomposed
        #expect(model.rows.last?.kind == .new(name: decomposed))
        model.query = decomposed + "a"
        #expect(model.rows.isEmpty)
        #expect(model.nameProblem != nil)
    }

    @Test func aDotOrTwoDotsIsNotOfferedAsATagAndSaysWhy() {
        let model = model(use: use)
        for name in [".", ".."] {
            model.query = name
            #expect(model.rows.isEmpty)
            #expect(model.nameProblem == ShellWords.tagProblem(.dotSegment))
        }
        model.query = "..."
        #expect(model.rows.last?.kind == .new(name: "..."))
        #expect(model.nameProblem == nil)
    }
}
