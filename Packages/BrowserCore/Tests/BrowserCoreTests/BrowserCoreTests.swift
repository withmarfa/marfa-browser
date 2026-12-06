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
        let report = await unsaved.flushAll()
        #expect(report.canProceed)
        #expect(Set(asked.names) == ["title", "body"])
    }

    @Test func aFieldThatCannotKeepItsTextBlocksTheQuit() async {
        let unsaved = UnsavedText()
        _ = unsaved.register("body") { .failed(reason: "The disk is full.") }
        let report = await unsaved.flushAll()
        #expect(!report.canProceed)
        #expect(report.failures == [.init(name: "body", reason: "The disk is full.")])
    }

    @Test func aFieldThatDoesNotAnswerCountsAsFailed() async {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        _ = unsaved.register("stuck") {
            try? await Task.sleep(for: .seconds(30))
            return .kept
        }
        let report = await unsaved.flushAll()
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
        _ = await unsaved.flushAll()
        #expect(asked.names.isEmpty)
        #expect(unsaved.count == 0)
    }
}

struct CommandTests {
    @Test func catalogKeepsTheFirstCommandPerIdentifier() {
        let other = BrowserCommand(id: BrowserCommand.find.id, title: "Other")
        let catalog = CommandCatalog(BrowserCommand.foundation, [other])
        #expect(catalog.commands.count == BrowserCommand.foundation.count)
        #expect(catalog.command(id: "find")?.title == "Find")
    }

    @Test func foundationShortcutsDoNotClash() {
        let shortcuts = BrowserCommand.foundation.compactMap(\.defaultShortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
    }
}

@MainActor
struct NavigationTests {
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
        #expect(first.fileCacheLimit == .gigabytes(5))
        first.theme = .dark
        first.itemOpening = .besideList
        first.fileCacheLimit = .unlimited
        let second = AppPreferences(defaults: defaults)
        #expect(second.theme == .dark)
        #expect(second.itemOpening == .besideList)
        #expect(second.fileCacheLimit == .unlimited)
    }

    @Test func theFormattingBarIsShownUntilThePersonHidesIt() throws {
        let suite = "BrowserCoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = AppPreferences(defaults: defaults)
        #expect(first.showFormattingBar)
        first.showFormattingBar = false
        #expect(AppPreferences(defaults: defaults).showFormattingBar == false)
        first.showFormattingBar = true
        #expect(AppPreferences(defaults: defaults).showFormattingBar)
    }
}

struct PlaceTests {
    @Test func aPlaceSurvivesEncoding() throws {
        let places: [Place] = [.home, .type("note"), .yourMarfa(.signIns), .search("a b")]
        for place in places {
            let data = try JSONEncoder().encode(place)
            #expect(try JSONDecoder().decode(Place.self, from: data) == place)
        }
    }
}
