import Foundation
import Testing

@testable import BrowserCore

/// What the registered fields were asked, kept where a main actor closure can write it.
@MainActor
private final class Asked {
    var names: [String] = []
}

@MainActor
struct UnsavedTextTests {
    @Test func flushReachesEveryRegisteredField() async {
        let unsaved = UnsavedText()
        let asked = Asked()
        _ = unsaved.register("title") {
            asked.names.append("title")
            return .kept
        }
        _ = unsaved.register("body") {
            asked.names.append("body")
            return .nothingToSave
        }
        let report = await unsaved.flushAll(reportShown: true)
        #expect(report.canProceed)
        #expect(Set(asked.names) == ["title", "body"])
    }

    @Test func aFieldThatCannotKeepItsTextBlocksTheQuit() async {
        let unsaved = UnsavedText()
        _ = unsaved.register("body") { .failed(reason: "The disk is full.") }
        let report = await unsaved.flushAll(reportShown: true)
        #expect(!report.canProceed)
        #expect(report.failures == [.init(name: "body", reason: "The disk is full.")])
    }

    @Test func aFieldThatDoesNotAnswerCountsAsFailed() async {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        _ = unsaved.register("stuck") {
            try? await Task.sleep(for: .seconds(30))
            return .kept
        }
        let report = await unsaved.flushAll(reportShown: true)
        #expect(report.failures.map(\.name) == ["stuck"])
    }

    @Test func anUnregisteredFieldIsNotAsked() async {
        let unsaved = UnsavedText()
        let asked = Asked()
        let registration = unsaved.register("gone") {
            asked.names.append("gone")
            return .kept
        }
        unsaved.unregister(registration)
        unsaved.unregister(registration)
        _ = await unsaved.flushAll(reportShown: true)
        #expect(asked.names.isEmpty)
        #expect(unsaved.count == 0)
    }

    @Test func aFlushOfSomeFieldsAsksOnlyThose() async {
        let unsaved = UnsavedText(timeout: .milliseconds(200))
        let asked = Asked()
        let title = unsaved.register("title") {
            asked.names.append("title")
            return .kept
        }
        let body = unsaved.register("body") {
            asked.names.append("body")
            return .failed(reason: "The disk is full.")
        }
        let gone = unsaved.register("gone") { .kept }
        unsaved.unregister(gone)
        _ = unsaved.register("other window") {
            asked.names.append("other window")
            return .kept
        }

        let report = await unsaved.flush([title, body, gone], reportShown: true)

        #expect(Set(asked.names) == ["title", "body"])
        #expect(report.failures == [.init(name: "body", reason: "The disk is full.")])
        #expect(await unsaved.flush([], reportShown: true).canProceed)
    }

    @Test func aFieldRenamedSinceItRegisteredIsReportedByItsNewName() async {
        let unsaved = UnsavedText()
        let field = unsaved.register("Text in “Plan”") { .failed(reason: "The disk is full.") }

        unsaved.rename(field, to: "Text in “Plan for Monday”")

        #expect(await unsaved.flushAll(reportShown: true).failures.map(\.name) == ["Text in “Plan for Monday”"])
    }

    @Test func goingAheadAnywayTellsEveryFieldStillRegistered() async {
        let unsaved = UnsavedText()
        let asked = Asked()
        _ = unsaved.register(
            "title", flush: { .failed(reason: "Refused.") }, wentAhead: { asked.names.append("title") })
        let gone = unsaved.register("gone", flush: { .kept }, wentAhead: { asked.names.append("gone") })
        _ = unsaved.register("plain") { .kept }
        unsaved.unregister(gone)

        unsaved.wentAhead()

        #expect(asked.names == ["title"])
    }

    @Test func aQuitThatStopsClearsTheFlagAndTellsTheFieldsStillRegistered() {
        let unsaved = UnsavedText()
        let asked = Asked()
        _ = unsaved.register(
            "report", flush: { .failed(reason: "Unread.") }, quitStopped: { asked.names.append("report") })
        let gone = unsaved.register("gone", flush: { .kept }, quitStopped: { asked.names.append("gone") })
        unsaved.unregister(gone)
        #expect(!unsaved.quitting)

        unsaved.quitStarted()
        #expect(unsaved.quitting)
        unsaved.quitStopped()

        #expect(!unsaved.quitting)
        #expect(asked.names == ["report"])
    }

    @Test func aQuitAskedForWhileOneIsUnderWayStartsNothing() {
        let unsaved = UnsavedText()

        #expect(unsaved.quitStarted())
        #expect(!unsaved.quitStarted(), "A second Command-Q never starts a second quit.")
        #expect(unsaved.quitting)

        unsaved.quitStopped()
        #expect(unsaved.quitStarted(), "After Don't Quit, the next quit starts.")
    }

    @Test func aQuitThatStopsAnswersEveryWaitingAskerNoOnce() {
        let unsaved = UnsavedText()
        var answers: [String] = []

        #expect(unsaved.quitStarted { answers.append("dock \($0)") })
        #expect(!unsaved.quitStarted { answers.append("logout \($0)") }, "A second quit waits for the first.")
        #expect(answers.isEmpty, "Nobody is answered before the quit is decided.")

        unsaved.quitStopped()
        #expect(answers == ["dock false", "logout false"])

        unsaved.quitStopped()
        unsaved.quitEnded()
        #expect(answers == ["dock false", "logout false"], "Each asker is answered once.")
    }

    @Test func aQuitThatEndsAnswersEveryWaitingAskerYesOnce() {
        let unsaved = UnsavedText()
        var answers: [String] = []

        unsaved.quitStarted { answers.append("dock \($0)") }
        unsaved.quitStarted { answers.append("script \($0)") }
        unsaved.quitEnded()
        #expect(answers == ["dock true", "script true"])

        unsaved.quitStopped()
        #expect(answers == ["dock true", "script true"], "Each asker is answered once.")
    }

    @Test func anAskerAfterAStoppedQuitHearsOnlyItsOwnQuit() {
        let unsaved = UnsavedText()
        var answers: [String] = []

        unsaved.quitStarted { answers.append("first \($0)") }
        unsaved.quitStopped()
        unsaved.quitStarted { answers.append("second \($0)") }
        unsaved.quitEnded()

        #expect(answers == ["first false", "second true"])
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyAFailureThatAnsweredInTimeIsToldItReachedTheReport() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(100))
        let asked = Asked()
        let late = Gate()
        let answered = Gate()
        _ = unsaved.register(
            "fast", flush: { .failed(reason: "Refused.") }, reported: { asked.names.append("fast") })
        _ = unsaved.register(
            "late",
            flush: {
                await late.wait()
                answered.open()
                return .failed(reason: "Refused.")
            }, reported: { asked.names.append("late") })
        _ = unsaved.register("kept", flush: { .kept }, reported: { asked.names.append("kept") })

        let report = await unsaved.flushAll(reportShown: true)

        #expect(
            report.failures == [
                .init(name: "fast", reason: "Refused."),
                .init(name: "late", reason: "It did not finish saving in time."),
            ])
        #expect(asked.names == ["fast"])
        late.open()
        await answered.wait()
        #expect(asked.names == ["fast"], "The late answer never reached the report the person reads.")
    }

    @Test func aFlushWhoseReportIsNotShownTellsNoFieldItReachedThePerson() async {
        let unsaved = UnsavedText()
        let asked = Asked()
        let body = unsaved.register(
            "body", flush: { .failed(reason: "Refused.") }, reported: { asked.names.append("body") })

        #expect(await unsaved.flushAll(reportShown: false).failures.map(\.name) == ["body"])
        #expect(await unsaved.flush([body], reportShown: false).failures.map(\.name) == ["body"])
        #expect(asked.names.isEmpty, "No one read either report.")

        #expect(await unsaved.flushAll(reportShown: true).failures.map(\.name) == ["body"])
        #expect(asked.names == ["body"], "A report the caller shows tells the field, as before.")
    }

    @Test func goingAheadLeavesTheQuitUnderWay() {
        let unsaved = UnsavedText()
        unsaved.quitStarted()

        unsaved.wentAhead()

        #expect(unsaved.quitting, "The app is quitting: no window asks on its way out.")
    }
}

/// What a field does when its view goes: it saves, and stays registered and is reported when it cannot.
@MainActor
struct LettingGoTests {
    /// The reports `unsaved` tells.
    private final class Told {
        var reports: [UnkeptTextReport] = []
    }

    private func told(_ unsaved: UnsavedText) -> Told {
        let told = Told()
        unsaved.tellNotKept = { told.reports.append($0) }
        return told
    }

    @Test func aFieldThatKeepsItsTextAsItGoesIsTakenOffTheList() async {
        let unsaved = UnsavedText()
        let told = told(unsaved)
        let asked = Asked()
        let field = unsaved.register("Name") {
            asked.names.append("Name")
            return .kept
        }

        await unsaved.letGo(field, item: "Plan", text: { "Lisbon" }).value

        #expect(asked.names == ["Name"], "The field saved as it went.")
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }

    @Test func aFieldThatCannotKeepItsTextStaysAndIsToldAtOnce() async throws {
        let unsaved = UnsavedText()
        let told = told(unsaved)
        let field = unsaved.register("Name") { .failed(reason: "The Marfa refused it.") }

        await unsaved.letGo(field, item: "Plan", text: { "Lisbon" }).value

        #expect(unsaved.holds(field))
        let report = try #require(told.reports.first)
        #expect(told.reports.count == 1)
        #expect(report.item == "Plan")
        #expect(report.failures == [.init(name: "Name", reason: "The Marfa refused it.")])
        #expect(report.text == "Lisbon")
        #expect(report.fields == [field])
        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.name) == ["Name"], "A later quit still lists it.")
    }

    @Test(.timeLimit(.minutes(1)))
    func aFieldThatDoesNotAnswerInTimeIsToldAndGoesWhenItsSaveLands() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        let told = told(unsaved)
        let save = Gate()
        let field = unsaved.register("Name") {
            await save.wait()
            return .kept
        }
        let landed = Gate()
        unsaved.observe(field, kept: { landed.open() })

        await unsaved.letGo(field).value

        #expect(told.reports.first?.failures.map(\.reason) == ["It did not finish saving in time."])
        #expect(unsaved.holds(field), "Until the save answers, a quit still asks.")
        save.open()
        await landed.wait()
        #expect(!unsaved.holds(field), "The save landed after its time, so nothing is left to ask about.")
    }

    @Test func aFieldLetGoGoesWhenALaterFlushKeepsItsText() async {
        let unsaved = UnsavedText()
        _ = told(unsaved)
        let answers = Answers([.failed(reason: "Offline."), .kept])
        let field = unsaved.register("Name") { answers.next() }

        await unsaved.letGo(field).value
        #expect(unsaved.holds(field))

        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        #expect(unsaved.count == 0)
    }

    @Test func aFieldStillShownIsNotTakenOffWhenAFlushKeepsItsText() async {
        let unsaved = UnsavedText()
        _ = unsaved.register("Name") { .kept }
        _ = await unsaved.flushAll(reportShown: true)
        #expect(unsaved.count == 1, "Only a field whose view went leaves the list by itself.")
    }

    @Test func aFieldNoLongerRegisteredTellsNothing() async {
        let unsaved = UnsavedText()
        let told = told(unsaved)
        let field = unsaved.register("Name") { .failed(reason: "No.") }
        unsaved.unregister(field)

        await unsaved.letGo(field).value

        #expect(told.reports.isEmpty)
    }

    @Test func aFieldThatFailsAsItGoesIsToldItsFailureReachedThePersonOnlyWhenTheReportShows() async {
        let unsaved = UnsavedText()
        let asked = Asked()
        let field = unsaved.register(
            "Name", flush: { .failed(reason: "No.") }, reported: { asked.names.append("Name") })

        await unsaved.letGo(field).value
        #expect(asked.names.isEmpty, "With no one to show a report, none reached the person.")

        let told = told(unsaved)
        await unsaved.letGo(field).value
        #expect(told.reports.count == 1)
        #expect(asked.names == ["Name"])
    }

    @Test func aFieldThatGoesFromTheListWhileItSavesIsNotToldOfAReportThatNeverShows() async {
        let unsaved = UnsavedText()
        let told = told(unsaved)
        let asked = Asked()
        let holder = Held()
        let field = unsaved.register(
            "Name",
            flush: {
                if let field = holder.field { unsaved.unregister(field) }
                return .failed(reason: "No.")
            }, reported: { asked.names.append("Name") })
        holder.field = field

        await unsaved.letGo(field).value

        #expect(told.reports.isEmpty)
        #expect(asked.names.isEmpty, "No report named the field, so it was not told one did.")
    }

    @Test func anObserverHearsGoingAheadAndAQuitStoppingAfterTheFieldsOwn() {
        let unsaved = UnsavedText()
        let asked = Asked()
        let field = unsaved.register(
            "Name", flush: { .kept }, wentAhead: { asked.names.append("field went ahead") },
            quitStopped: { asked.names.append("field stopped") })

        unsaved.observe(
            field, wentAhead: { asked.names.append("report went ahead") },
            quitStopped: { asked.names.append("report stopped") })
        unsaved.wentAhead()
        unsaved.quitStopped()

        #expect(asked.names == ["field went ahead", "report went ahead", "field stopped", "report stopped"])
    }

    @Test func patienceAnswersATaskThatFinishesAndGivesUpOnOneThatDoesNot() async {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        #expect(await unsaved.withinPatience(Task { 7 }) == 7)
        let slow = Task { () -> Int in
            try? await Task.sleep(for: .seconds(5))
            return 8
        }
        #expect(await unsaved.withinPatience(slow) == nil)
        slow.cancel()
    }
}

/// A wait that ends only when the test opens it, so a save answers before or after a time limit by the test's choice
/// rather than by which of two sleeps wakes first.
@MainActor
private final class Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

/// A field's registration, for its own flush to reach.
@MainActor
private final class Held {
    var field: UnsavedText.Registration?
}

/// Answers a flush with each outcome in turn, then with the last.
@MainActor
private final class Answers {
    private var outcomes: [FlushOutcome]

    init(_ outcomes: [FlushOutcome]) {
        self.outcomes = outcomes
    }

    func next() -> FlushOutcome {
        outcomes.count > 1 ? outcomes.removeFirst() : outcomes[0]
    }
}

struct CommandTests {
    @Test func catalogKeepsTheFirstCommandPerIdentifier() {
        let other = BrowserCommand(id: BrowserCommand.back.id, title: "Other")
        let catalog = CommandCatalog(BrowserCommand.foundation, [other])
        #expect(catalog.commands.count == BrowserCommand.foundation.count)
        #expect(catalog.command(id: BrowserCommand.back.id)?.title == "Back")
    }

    @Test func foundationShortcutsDoNotClash() {
        let shortcuts = BrowserCommand.foundation.compactMap(\.defaultShortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
    }
}

@MainActor
struct NavigationTests {
    @Test func beginSetsThePlaceWithNothingToGoBackTo() {
        let hub = NavigationHub()
        hub.begin(at: .feed)
        #expect(hub.place == .feed)
        #expect(!hub.canGoBack)
    }

    @Test func beginDoesNothingOnceTheHubHasMoved() {
        let moved = NavigationHub()
        moved.go(to: .bin)
        moved.begin(at: .feed)
        #expect(moved.place == .bin)

        let showing = NavigationHub()
        showing.show(item: "a")
        showing.begin(at: .feed)
        #expect(showing.place == .home)

        let opening = NavigationHub()
        opening.open("a")
        opening.begin(at: .feed)
        #expect(opening.place == .home)
    }

    @Test func backAndForwardWalkThePlaces() {
        let hub = NavigationHub()
        hub.go(to: .feed)
        hub.go(to: .bin)
        hub.back()
        #expect(hub.place == .feed)
        hub.forward()
        #expect(hub.place == .bin)
        hub.back()
        hub.go(to: .library)
        #expect(!hub.canGoForward)
    }

    @Test func anItemShownInAPlaceIsOneStepOfTheHistory() {
        let hub = NavigationHub()
        hub.go(to: .library)
        hub.show(item: "a")
        hub.go(to: .feed)
        hub.back()
        #expect(hub.place == .library)
        #expect(hub.openItemID == "a")
        hub.back()
        #expect(hub.place == .library)
        #expect(hub.openItemID == nil)
        hub.forward()
        #expect(hub.openItemID == "a")
        hub.forward()
        #expect(hub.place == .feed)
        #expect(hub.openItemID == nil)
    }

    @Test func goingToThePlaceShownClosesTheItemAndShowingTheSameItemChangesNothing() {
        let hub = NavigationHub()
        hub.go(to: .library)
        hub.show(item: "a")
        hub.show(item: "a")
        hub.go(to: .library)
        #expect(hub.openItemID == nil)
        hub.back()
        #expect(hub.openItemID == "a")
        hub.back()
        #expect(hub.openItemID == nil)
        #expect(hub.canGoBack)
    }

    @Test func anOpenRequestIsTakenOnce() {
        let hub = NavigationHub()
        hub.open("item-1", as: .ownWindow)
        #expect(hub.takeOpenRequest() == .init(itemID: "item-1", opening: .ownWindow))
        #expect(hub.takeOpenRequest() == nil)
    }
}

@MainActor
struct PreferencesTests {
    @Test func settingsRoundTripThroughDefaults() throws {
        let suite = "BrowserCoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = AppPreferences(defaults: defaults)
        #expect(first.theme == .system)
        #expect(first.fileCacheLimit == .automatic)
        first.theme = .dark
        first.itemOpening = .besideList
        first.fileCacheLimit = .unlimited
        #expect(first.showsFormattingBar)
        first.showsFormattingBar = false
        let second = AppPreferences(defaults: defaults)
        #expect(second.theme == .dark)
        #expect(second.itemOpening == .besideList)
        #expect(second.fileCacheLimit == .unlimited)
        #expect(!second.showsFormattingBar)
        for limit in FileCacheLimit.choices {
            second.fileCacheLimit = limit
            #expect(AppPreferences(defaults: defaults).fileCacheLimit == limit)
        }
    }
}

@MainActor
struct AppearancePreferencesTests {
    private func scratch() throws -> (UserDefaults, () -> Void) {
        let suite = "BrowserCoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, { defaults.removePersistentDomain(forName: suite) })
    }

    @Test func choicesStartAtTheirDefaults() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.windowTint == .sky)
        #expect(preferences.accent == .system)
        #expect(preferences.interfaceStyle == .classic)
        #expect(preferences.toolbarStyle == .standard)
        #expect(preferences.typeIconStyle == .colour)
        #expect(preferences.startingPlace == .home)
        #expect(preferences.lastPlace(in: "a") == nil)
        #expect(preferences.settingsPane == nil)
    }

    @Test func choicesPersist() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        let first = AppPreferences(defaults: defaults)
        first.windowTint = .custom(ColourValue(red: 0x5B / 255, green: 0x3A / 255, blue: 0x5E / 255))
        first.accent = .orange
        first.interfaceStyle = .glass
        first.toolbarStyle = .native
        first.typeIconStyle = .grey
        first.startingPlace = .whereYouLeftOff
        first.setLastPlace(.type("core.note"), in: "a")
        first.settingsPane = "appearance"
        let second = AppPreferences(defaults: defaults)
        #expect(second.windowTint == first.windowTint)
        #expect(second.accent == .orange)
        #expect(second.interfaceStyle == .glass)
        #expect(second.toolbarStyle == .native)
        #expect(second.typeIconStyle == .grey)
        #expect(second.startingPlace == .whereYouLeftOff)
        #expect(second.lastPlace(in: "a") == .type("core.note"))
        #expect(second.lastPlace(in: "b") == nil)
        #expect(second.settingsPane == "appearance")
        second.accent = .custom(ColourValue(red: 1, green: 0, blue: 0))
        #expect(AppPreferences(defaults: defaults).accent == .custom(ColourValue(red: 1, green: 0, blue: 0)))
    }

    @Test func aStoredValueNobodyKnowsFallsBackToTheDefault() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        defaults.set("mauve", forKey: AppPreferences.Key.windowTint)
        defaults.set("custom:zzzzzz", forKey: AppPreferences.Key.accent)
        defaults.set("frosted", forKey: AppPreferences.Key.interfaceStyle)
        defaults.set("floating", forKey: AppPreferences.Key.toolbarStyle)
        defaults.set("rainbow", forKey: AppPreferences.Key.typeIconStyle)
        defaults.set("anywhere", forKey: AppPreferences.Key.startingPlace)
        defaults.set(Data("not a place".utf8), forKey: AppPreferences.Key.lastPlace("a"))
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.windowTint == .sky)
        #expect(preferences.accent == .system)
        #expect(preferences.interfaceStyle == .classic)
        #expect(preferences.toolbarStyle == .standard)
        #expect(preferences.typeIconStyle == .colour)
        #expect(preferences.startingPlace == .home)
        #expect(preferences.lastPlace(in: "a") == nil)
    }
}

@MainActor
struct EditorPreferencesTests {
    private func scratch() throws -> (UserDefaults, () -> Void) {
        let suite = "BrowserCoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, { defaults.removePersistentDomain(forName: suite) })
    }

    @Test func textChoicesStartAtTheirDefaults() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.editorFont == AppPreferences.systemFont)
        #expect(preferences.editorCodeFont == AppPreferences.systemFont)
        #expect(preferences.editorTextSize == 15)
        #expect(preferences.editorPageWidth == .standard)
        #expect(preferences.checksSpelling)
        #expect(!preferences.usesSmartQuotes)
        #expect(preferences.continuesLists)
    }

    @Test func textChoicesPersist() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        let first = AppPreferences(defaults: defaults)
        first.editorFont = "Charter"
        first.editorCodeFont = "Menlo"
        first.editorTextSize = 18
        first.editorPageWidth = .wide
        first.checksSpelling = false
        first.usesSmartQuotes = true
        first.continuesLists = false
        let second = AppPreferences(defaults: defaults)
        #expect(second.editorFont == "Charter")
        #expect(second.editorCodeFont == "Menlo")
        #expect(second.editorTextSize == 18)
        #expect(second.editorPageWidth == .wide)
        #expect(!second.checksSpelling)
        #expect(second.usesSmartQuotes)
        #expect(!second.continuesLists)
    }

    @Test func aStoredValueNobodyKnowsFallsBackToTheDefault() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        defaults.set("  ", forKey: AppPreferences.Key.editorFont)
        defaults.set(7, forKey: AppPreferences.Key.editorTextSize)
        defaults.set("huge", forKey: AppPreferences.Key.editorPageWidth)
        defaults.set("yes", forKey: AppPreferences.Key.checksSpelling)
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.editorFont == AppPreferences.systemFont)
        #expect(preferences.editorTextSize == 15)
        #expect(preferences.editorPageWidth == .standard)
        #expect(preferences.checksSpelling)
    }

    @Test func everySizeAndWidthIsOfferedOnceInOrder() {
        #expect(AppPreferences.editorTextSizes.contains(AppPreferences.defaultEditorTextSize))
        #expect(AppPreferences.editorTextSizes == AppPreferences.editorTextSizes.sorted())
        #expect(Set(AppPreferences.editorTextSizes).count == AppPreferences.editorTextSizes.count)
        #expect(EditorPageWidth.allCases.map(\.rawValue) == ["narrow", "standard", "wide"])
    }
}

struct StartingPlaceTests {
    @Test func eachChoiceOpensOnItsOwnPlace() {
        #expect(StartingPlace.home.place(lastPlace: .bin) == .home)
        #expect(StartingPlace.items.place(lastPlace: .bin) == .allItems)
        #expect(StartingPlace.whereYouLeftOff.place(lastPlace: .bin) == .bin)
    }

    @Test func whereYouLeftOffWithNothingStoredOpensOnHome() {
        #expect(StartingPlace.whereYouLeftOff.place(lastPlace: nil) == .home)
    }
}

struct PlaceTests {
    @Test func aPlaceSurvivesEncoding() throws {
        let places: [Place] = [.home, .type("note"), .yourMarfa(.signIns), .tag("a b")]
        for place in places {
            let data = try JSONEncoder().encode(place)
            #expect(try JSONDecoder().decode(Place.self, from: data) == place)
        }
    }
}

struct MarkdownHeadingsTests {
    @Test func headingsComeInOrderWithoutTheirMarks() {
        #expect(MarkdownHeadings.of("# One\ntext\n## Two ##\n###### Six") == ["One", "Two", "Six"])
    }

    @Test func aLineThatIsNotAHeadingIsLeftOut() {
        #expect(MarkdownHeadings.of("#tag\n####### seven\n    # indented code\n# \n#\ntext # not") == [])
    }

    @Test func headingsInFencedCodeAreLeftOut() {
        #expect(MarkdownHeadings.of("```sh\n# comment\n```\n# Real\n~~~\n# no\n~~~\n") == ["Real"])
    }

    @Test func aClosingRunOfHashesIsStrippedOnlyAfterASpace() {
        #expect(MarkdownHeadings.of("## Learning C#") == ["Learning C#"])
        #expect(MarkdownHeadings.of("# F#") == ["F#"])
        #expect(MarkdownHeadings.of("# Issue #12 #") == ["Issue #12"])
        #expect(MarkdownHeadings.of("## Two ##   ") == ["Two"])
        #expect(MarkdownHeadings.of("## ###\n# Next") == ["Next"])
    }

    @Test func aFenceIndentedByFourSpacesIsCodeAndOpensNothing() {
        #expect(MarkdownHeadings.of("    ```\n# Real\n") == ["Real"])
        #expect(MarkdownHeadings.of("   ```\n# no\n   ```\n# Real") == ["Real"])
    }

    @Test func aFenceClosesOnlyOnAtLeastAsLongARunWithNothingAfterIt() {
        #expect(MarkdownHeadings.of("````\n```\n# no\n````\n# Real") == ["Real"])
        #expect(MarkdownHeadings.of("```\n``` text\n# no\n```\n# Real") == ["Real"])
        #expect(MarkdownHeadings.of("``` a`b\n# Real") == ["Real"])
    }

    @Test func lineEndingsOfEitherKindEndALine() {
        #expect(MarkdownHeadings.of("# One\r\ntext\r\n## Two\r\n") == ["One", "Two"])
    }

    @Test func anEmptyTextHasNoHeadings() {
        #expect(MarkdownHeadings.of("").isEmpty)
    }

    @Test func aTextWithManyHeadingsStopsAtTheLimit() {
        let text = (0..<(MarkdownHeadings.most + 50)).map { "# H\($0)" }.joined(separator: "\n")
        #expect(MarkdownHeadings.of(text).count == MarkdownHeadings.most)
    }

    @Test func theFavouriteTagIsTheStarsAndNotALabel() {
        let detail = ItemDetail(tags: ["favorite", "later"])
        #expect(detail.isFavourite)
        #expect(detail.shownTags == ["later"])
        #expect(!ItemDetail(tags: ["later"]).isFavourite)
    }

    @Test func theHeadingsOfAFiveMegabyteTextWithNoneAreFoundInLinearTime() {
        let line = "Some ordinary words in a line of text, with `code` and a #tag, and a # not at the start.\n"
        let text = String(repeating: line, count: 5 * 1024 * 1024 / line.utf8.count + 1) + "# The end\n"
        #expect(text.utf8.count >= 5 * 1024 * 1024)
        var headings: [String] = []
        let time = ContinuousClock().measure { headings = MarkdownHeadings.of(text) }
        print("MarkdownHeadings.of on \(text.utf8.count) bytes took \(time)")
        #expect(headings == ["The end"])
        // About 0.25 s on a MacBook and 1.3 s on a CI runner in Debug; a parse that is not linear takes minutes.
        #expect(time < .seconds(5))
    }
}

struct TypeCountsTests {
    private let types = [
        TypeEntry(id: "core.file", label: "File", plural: "Files"),
        TypeEntry(id: "core.image", label: "Image", plural: "Images", parent: "core.file"),
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
    ]

    @Test func aTypeCountsTheTypesBeneathIt() {
        let counts = TypeCounts.including(subtypes: ["core.image": 3, "core.file": 2, "core.note": 5], in: types)
        #expect(counts == ["core.file": 5, "core.image": 3, "core.note": 5, "core.task": 0])
    }

    @Test func aTypeTheCatalogDoesNotKnowCountsOnlyForItself() {
        let counts = TypeCounts.including(subtypes: ["x.odd": 4], in: types)
        #expect(counts["x.odd"] == 4)
        #expect(counts["core.note"] == 0)
    }

    @Test func aLoopInTheCatalogDoesNotHangTheSum() {
        let loop = [
            TypeEntry(id: "a", label: "A", plural: "As", parent: "b"),
            TypeEntry(id: "b", label: "B", plural: "Bs", parent: "a"),
        ]
        #expect(TypeCounts.including(subtypes: ["a": 1], in: loop) == ["a": 1, "b": 1])
    }

    @Test func allIsTheSumOfEveryTypeOnce() {
        #expect(TypeCounts.all(["core.image": 3, "core.note": 5]) == 8)
        #expect(TypeCounts.all([:]) == 0)
    }
}

@MainActor
struct FontCatalogueTests {
    private let catalogue = FontCatalogue(families: ["Zapfino", "Charter", "Menlo"], monospaced: ["Menlo"])

    @Test func theMacsOwnFontComesFirstThenTheFamiliesInOrder() {
        #expect(catalogue.textChoices == [AppPreferences.systemFont, "Charter", "Menlo", "Zapfino"])
        #expect(catalogue.codeChoices == [AppPreferences.systemFont, "Menlo"])
    }

    @Test func aFamilyThatIsNotInstalledShowsTheDefault() {
        #expect(catalogue.textFont("Charter") == "Charter")
        #expect(catalogue.textFont("Gone Sans") == AppPreferences.systemFont)
        #expect(catalogue.codeFont("Menlo") == "Menlo")
        #expect(catalogue.codeFont("Charter") == AppPreferences.systemFont)
    }

    @Test func thisMacOffersItsOwnFontsForTextAndCode() {
        let installed = FontCatalogue.installed
        #expect(!installed.families.isEmpty)
        #expect(!installed.monospaced.isEmpty)
        #expect(installed.monospaced.allSatisfy { installed.families.contains($0) })
    }

    @Test func familiesThatCannotDrawLatinTextAreNotOffered() {
        let installed = FontCatalogue.installed
        #expect(installed.families.contains("Helvetica Neue"))
        #expect(installed.monospaced.contains("Menlo"))
        for name in ["Symbol", "Zapf Dingbats", "Apple Color Emoji"] {
            #expect(!installed.families.contains(name))
        }
    }
}
