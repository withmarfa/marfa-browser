import AppKit
import BrowserCore
import Foundation
import Testing

@testable import AppSettings

@MainActor
private final class FakeDock: DockIconSurface {
    private(set) var shown: [NSImage?] = []
    var appearance = IconAppearance.light
    private var handlers: [@MainActor () -> Void] = []

    func show(_ image: NSImage?) { shown.append(image) }
    func observeAppearance(_ handler: @escaping @MainActor () -> Void) { handlers.append(handler) }

    var observers: Int { handlers.count }

    func change(to appearance: IconAppearance) {
        self.appearance = appearance
        for handler in handlers { handler() }
    }
}

@MainActor
struct AppIconTests {
    @Test func theStandardIconIsTheDefaultAndLeavesTheDockToTheBundle() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let dock = FakeDock()
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        #expect(store.choice == .sky)
        store.applyChoice()
        #expect(dock.shown.count == 1)
        #expect(dock.shown[0] == nil)
    }

    @Test func aChosenIconIsKeptAndShownInTheDock() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let dock = FakeDock()
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        store.choice = .marigold
        #expect(scratch.defaults.string(forKey: AppIconStore.storageKey) == "marigold")
        let image = dock.shown.last ?? nil
        #expect(image?.size == NSSize(width: 1024, height: 1024))
    }

    @Test func theChoiceIsAppliedAgainAtTheNextLaunch() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        AppIconStore(defaults: scratch.defaults, surface: FakeDock()).choice = .leaf
        let dock = FakeDock()
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        #expect(store.choice == .leaf)
        #expect(dock.shown.isEmpty)
        store.applyChoice()
        #expect((dock.shown.last ?? nil) != nil)
    }

    @Test func choosingTheStandardIconAgainHandsTheDockBack() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let dock = FakeDock()
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        store.choice = .cobalt
        store.choice = .sky
        #expect(dock.shown.count == 2)
        #expect(dock.shown[1] == nil)
        #expect(scratch.defaults.string(forKey: AppIconStore.storageKey) == "sky")
    }

    @Test func aStoredNameThatIsNoIconFallsBackToTheStandardOne() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        scratch.defaults.set("chartreuse", forKey: AppIconStore.storageKey)
        #expect(AppIconStore(defaults: scratch.defaults, surface: FakeDock()).choice == .standard)
    }

    @Test func allSixRealIconsShipWithThePackage() {
        #expect(AppIconChoice.allCases.map(\.rawValue) == ["sky", "cobalt", "sea", "leaf", "marigold", "adobe"])
        for choice in AppIconChoice.allCases {
            #expect(choice.artwork != nil, "\(choice.rawValue) has no picture")
            #expect(choice.dockImage != nil)
        }
    }

    @Test func theDockTileIsRoundedWithClearCornersAndAnInsetOfOneHundred() throws {
        let image = try #require(AppIconChoice.cobalt.dockImage)
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
        NSGraphicsContext.restoreGraphicsState()
        #expect(bitmap.colorAt(x: 4, y: 4)?.alphaComponent == 0)
        #expect(bitmap.colorAt(x: 104, y: 104)?.alphaComponent == 0)
        #expect(bitmap.colorAt(x: 512, y: 512)?.alphaComponent == 1)
        #expect(bitmap.colorAt(x: 512, y: 110)?.alphaComponent == 1)
    }
}

@MainActor
struct AppIconAppearanceTests {
    @Test func theAppearanceIsReadFromTheSystemsOwn() throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        #expect(IconAppearance(light) == .light)
        #expect(IconAppearance(dark) == .dark)
    }

    @Test func lightUsesTheLightPictureAndDarkFallsBackToItWhileNoDarkOneExists() {
        #expect(AppIconChoice.leaf.artworkNames(for: .light) == ["marfa-app-icon-leaf-1024"])
        #expect(
            AppIconChoice.leaf.artworkNames(for: .dark) == [
                "marfa-app-icon-leaf-dark-1024", "marfa-app-icon-leaf-1024",
            ])
        for choice in AppIconChoice.allCases {
            #expect(choice.artwork(for: .dark) != nil, "\(choice.rawValue) draws nothing in the dark")
            #expect(choice.dockImage(for: .dark)?.size == NSSize(width: 1024, height: 1024))
        }
    }

    @Test func aChosenIconIsDrawnAgainWhenTheAppearanceChanges() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let dock = FakeDock()
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        store.choice = .sea
        let before = dock.shown.count
        dock.change(to: .dark)
        #expect(dock.shown.count == before + 1)
        #expect((dock.shown.last ?? nil) != nil)
        dock.change(to: .light)
        #expect(dock.shown.count == before + 2)
    }

    @Test func theStandardIconIsNotTouchedWhenTheAppearanceChanges() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let dock = FakeDock()
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        store.applyChoice()
        dock.change(to: .dark)
        dock.change(to: .light)
        #expect(dock.shown.count == 1)
        #expect(dock.shown[0] == nil)
    }

    @Test func theAppearanceIsWatchedOnlyOnce() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let dock = FakeDock()
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        store.applyChoice()
        store.choice = .adobe
        store.choice = .sky
        #expect(dock.observers == 1)
    }

    @Test func goingBackToTheStandardIconClearsAnythingGivenInTheDark() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let dock = FakeDock()
        dock.appearance = .dark
        let store = AppIconStore(defaults: scratch.defaults, surface: dock)
        store.choice = .cobalt
        store.choice = .sky
        #expect(dock.shown.count == 2)
        #expect(dock.shown[1] == nil)
    }
}

@MainActor
private final class FakeCache: FileCacheControl {
    var isAvailable = true
    var held: UInt64 = 1_200_000_000
    var failing = false
    private(set) var cleared = 0

    struct Failure: Error {}

    func heldBytes() async throws -> UInt64 {
        if failing { throw Failure() }
        return held
    }

    func clearFetchedFiles() async throws {
        if failing { throw Failure() }
        cleared += 1
        held = 0
    }
}

@MainActor
struct FileCacheTests {
    @Test func theSizeHeldIsReadAndWrittenInTheMacsUnits() async {
        let cache = FakeCache()
        let model = FileCacheModel(control: cache)
        #expect(model.heldText == nil)
        await model.refresh()
        #expect(model.heldBytes == 1_200_000_000)
        #expect(model.heldText == "1.2 GB")
    }

    @Test func clearingRemovesTheFilesAndReadsTheSizeAgain() async {
        let cache = FakeCache()
        let model = FileCacheModel(control: cache)
        await model.refresh()
        await model.clear()
        #expect(cache.cleared == 1)
        #expect(model.heldBytes == 0)
        #expect(!model.isBusy)
    }

    @Test func aFailureIsSaidAndKeepsNoStaleSize() async {
        let cache = FakeCache()
        let model = FileCacheModel(control: cache)
        await model.refresh()
        cache.failing = true
        await model.clear()
        #expect(model.problem == Words.cacheChangeFailed)
        #expect(model.heldBytes == nil)
        cache.failing = false
        await model.refresh()
        #expect(model.problem == nil)
        #expect(model.heldBytes == 1_200_000_000)
    }

    @Test func withNoMarfaOpenNothingIsReadOrChanged() async {
        let cache = FakeCache()
        cache.isAvailable = false
        let model = FileCacheModel(control: cache)
        await model.refresh()
        await model.clear()
        #expect(!model.isAvailable)
        #expect(model.heldBytes == nil)
        #expect(cache.cleared == 0)
    }
}

@MainActor
struct FileCacheSettingTests {
    @Test func theLimitThePersonChoosesIsWhatTheNextOpenReadsFromThePreferences() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let preferences = AppPreferences(defaults: scratch.defaults)
        for limit in FileCacheLimit.choices {
            preferences.fileCacheLimit = limit
            #expect(AppPreferences(defaults: scratch.defaults).fileCacheLimit == limit)
        }
    }

    @Test func theChoicesAreOneFiveAndTwentyGigabytesOrUnlimited() {
        #expect(FileCacheLimit.choices.map(\.bytes) == [1_000_000_000, 5_000_000_000, 20_000_000_000, nil])
    }
}
