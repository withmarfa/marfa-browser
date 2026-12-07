import AppKit
import BrowserCore
import Foundation
import SwiftUI
import Testing

@testable import AppSettings

private let newItem = BrowserCommand(id: "a.new", title: "New", defaultShortcut: CommandShortcut("n"), menu: .file)
private let open = BrowserCommand(id: "a.open", title: "Open", defaultShortcut: CommandShortcut("o"), menu: .file)
private let bare = BrowserCommand(id: "a.bare", title: "Bare", menu: .file)
private let search = BrowserCommand(
    id: "a.search", title: "Search", defaultShortcut: CommandShortcut("f", [.command, .shift]), menu: .go)
private let loose = BrowserCommand(id: "a.loose", title: "Loose")

/// Registers nothing on the Mac: it keeps the shortcuts it was given, and refuses the ones a test says another app holds.
@MainActor
final class FakeRegistrar: HotKeyRegistering {
    var refused: [CommandShortcut: HotKeyRefusal] = [:]
    private(set) var held: [HotKeyToken: (shortcut: CommandShortcut, handler: @MainActor () -> Void)] = [:]
    private var next: UInt32 = 1

    var heldShortcuts: [CommandShortcut] { held.values.map(\.shortcut) }

    func register(_ shortcut: CommandShortcut, handler: @escaping @MainActor () -> Void) throws(HotKeyRefusal)
        -> HotKeyToken
    {
        if let refusal = refused[shortcut] { throw refusal }
        if held.values.contains(where: { $0.shortcut == shortcut }) { throw .heldByAnotherApp }
        let token = HotKeyToken(next)
        next += 1
        held[token] = (shortcut, handler)
        return token
    }

    func unregister(_ token: HotKeyToken) {
        held[token] = nil
    }

    /// Presses a held shortcut.
    func press(_ shortcut: CommandShortcut) {
        held.values.first { $0.shortcut == shortcut }?.handler()
    }
}

@MainActor
private func makeStore(_ scratch: ScratchDefaults, registrar: FakeRegistrar = FakeRegistrar()) -> ShortcutStore {
    ShortcutStore(
        catalog: CommandCatalog([newItem, open, bare, search, loose], [.settings]), defaults: scratch.defaults,
        registrar: registrar)
}

struct ShortcutRulesTests {
    @Test func aKeyNeedsCommandControlOrOptionToBeAShortcut() {
        #expect(ShortcutRules.shortcut(key: "n", modifiers: []) == nil)
        #expect(ShortcutRules.shortcut(key: "n", modifiers: .shift) == nil)
        #expect(ShortcutRules.shortcut(key: "n", modifiers: .command) == CommandShortcut("n"))
        #expect(ShortcutRules.shortcut(key: "n", modifiers: .control) == CommandShortcut("n", .control))
        #expect(ShortcutRules.shortcut(key: "n", modifiers: .option) == CommandShortcut("n", .option))
    }

    @Test func aFunctionKeyNeedsNoModifier() {
        #expect(ShortcutRules.shortcut(key: "\u{F704}", modifiers: []) == CommandShortcut("\u{F704}", []))
    }

    @Test func aShiftedLetterIsTheSameKeyWithShiftHeld() {
        #expect(
            ShortcutRules.shortcut(key: "F", modifiers: [.command, .shift]) == CommandShortcut("f", [.command, .shift]))
    }

    @Test func shortcutsAreWrittenAsTheMenuBarWritesThem() {
        #expect(ShortcutRules.display(CommandShortcut("f", [.command, .shift])) == "⇧⌘F")
        #expect(ShortcutRules.display(CommandShortcut("\u{7F}")) == "⌘⌫")
        #expect(ShortcutRules.display(CommandShortcut("o", [.command, .option])) == "⌥⌘O")
        #expect(ShortcutRules.display(CommandShortcut("c", [.control, .command])) == "⌃⌘C")
        #expect(ShortcutRules.display(CommandShortcut("c", .control)) == "⌃C")
        #expect(!ShortcutRules.display(CommandShortcut("c", .control)).contains("^"))
        #expect(ShortcutRules.display(modifiers: [.command, .control, .shift, .option]) == "⌃⌥⇧⌘")
        #expect(ShortcutRules.display(modifiers: []) == "")
        #expect(ShortcutRules.display(CommandShortcut("\u{F704}", [])) == "F1")
        #expect(ShortcutRules.display(CommandShortcut("\u{F702}", .command)) == "⌘←")
    }

    @Test func theMacKeepsItsOwnShortcuts() {
        #expect(ReservedShortcut.holding(CommandShortcut("q")) == .quit)
        #expect(ReservedShortcut.holding(CommandShortcut("c")) == .copy)
        #expect(ReservedShortcut.holding(CommandShortcut("q", [.command, .shift])) == nil)
        #expect(ReservedShortcut.allCases.allSatisfy { !$0.purpose.isEmpty })
    }

    @MainActor
    @Test func aKeyPressBecomesAShortcutWithItsPlainKey() throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
                context: nil, characters: "F", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3))
        #expect(CommandShortcut(event: event) == CommandShortcut("f", [.command, .shift]))
        let plain = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3))
        #expect(CommandShortcut(event: plain) == nil)
    }
}

@MainActor
struct ShortcutStoreTests {
    @Test func aCommandHasItsDefaultUntilThePersonChangesIt() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        #expect(store.shortcut(for: newItem) == CommandShortcut("n"))
        #expect(store.shortcut(for: bare) == nil)
        #expect(!store.hasChanges)
        #expect(store.overrides.isEmpty)
    }

    @Test func aChosenShortcutReplacesTheDefaultAndShowsInTheOverrides() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(CommandShortcut("j", [.command, .option]), for: newItem)
        #expect(store.shortcut(for: newItem) == CommandShortcut("j", [.command, .option]))
        #expect(store.isChanged(newItem))
        #expect(store.overrides[newItem.id] == .some(CommandShortcut("j", [.command, .option])))
    }

    @Test func clearingLeavesTheCommandWithNoShortcutNotItsDefault() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(nil, for: newItem)
        #expect(store.shortcut(for: newItem) == nil)
        #expect(store.overrides[newItem.id] == .some(nil))
        store.set(nil, for: bare)
        #expect(!store.isChanged(bare))
    }

    @Test func choosingTheDefaultAgainIsNoChange() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(CommandShortcut("j"), for: newItem)
        store.set(CommandShortcut("n"), for: newItem)
        #expect(!store.hasChanges)
    }

    @Test func choicesAreKeptOnThisMacIncludingNone() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let first = makeStore(scratch)
        first.set(CommandShortcut("j", [.command, .option]), for: newItem)
        first.set(nil, for: open)
        first.set(CommandShortcut("\u{7F}"), for: bare)
        let second = makeStore(scratch)
        #expect(second.shortcut(for: newItem) == CommandShortcut("j", [.command, .option]))
        #expect(second.shortcut(for: open) == nil)
        #expect(second.shortcut(for: bare) == CommandShortcut("\u{7F}"))
        #expect(second.shortcut(for: search) == search.defaultShortcut)
    }

    @Test func storedChoicesThatCannotBeReadAreIgnored() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        scratch.defaults.set(Data("not json".utf8), forKey: ShortcutStore.storageKey)
        #expect(makeStore(scratch).overrides.isEmpty)
    }

    @Test func restoringDefaultsGivesEveryCommandItsOwnShortcutBack() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(CommandShortcut("j"), for: newItem)
        store.set(nil, for: open)
        store.restoreDefaults()
        #expect(store.shortcut(for: newItem) == CommandShortcut("n"))
        #expect(store.shortcut(for: open) == CommandShortcut("o"))
        #expect(makeStore(scratch).overrides.isEmpty)
    }

    @Test func aShortcutAnotherCommandHoldsIsTaken() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        #expect(store.verdict(of: CommandShortcut("o"), for: newItem) == .taken(by: .command(open)))
        #expect(store.verdict(of: CommandShortcut("o"), for: open) == .free)
        #expect(store.verdict(of: CommandShortcut("k"), for: newItem) == .free)
    }

    @Test func aShortcutAChangedCommandLeftIsFreeAgain() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(CommandShortcut("j"), for: open)
        #expect(store.verdict(of: CommandShortcut("o"), for: newItem) == .free)
        #expect(store.verdict(of: CommandShortcut("j"), for: newItem) == .taken(by: .command(open)))
    }

    @Test func aShortcutTheMacKeepsIsReserved() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        #expect(
            store.verdict(of: CommandShortcut("q"), for: newItem) == .reserved(purpose: ReservedShortcut.quit.purpose))
        #expect(
            store.verdict(of: CommandShortcut(","), for: newItem)
                == .reserved(purpose: ReservedShortcut.settings.purpose))
    }

    @Test func replacingTakesTheShortcutFromItsHolder() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.replace(CommandShortcut("o"), on: newItem, takingFrom: open)
        #expect(store.shortcut(for: newItem) == CommandShortcut("o"))
        #expect(store.shortcut(for: open) == nil)
        #expect(makeStore(scratch).shortcut(for: open) == nil)
    }

    @Test func theMenusReadTheOverridesInTheShapeTheShellKeeps() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(nil, for: open)
        store.set(CommandShortcut("j"), for: bare)
        let overrides: [String: CommandShortcut?] = store.overrides
        #expect(overrides.count == 2)
        #expect(overrides[open.id] == .some(nil))
        #expect(overrides[bare.id] == .some(CommandShortcut("j")))
    }

    @Test func thePaneOffersEveryCommandButTheOneTheSystemBinds() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        #expect(store.commands.map(\.id) == ["a.new", "a.open", "a.bare", "a.search", "a.loose"])
        #expect(store.sections.map(\.menu) == [.file, .go, .none])
        #expect(store.sections.first?.commands == [newItem, open, bare])
        #expect(store.sections.allSatisfy { !$0.title.isEmpty })
    }

    @Test func thePaneOffersNoCommandNothingBacks() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let selectAll = BrowserCommand(id: "list.select-all", title: "Select All Items", menu: .none)
        let store = ShortcutStore(
            catalog: CommandCatalog([newItem, BrowserCommand.find, selectAll]), defaults: scratch.defaults)
        #expect(store.commands.map(\.id) == ["a.new"])
    }
}

@MainActor
struct ShortcutRecordingTests {
    private func make(_ scratch: ScratchDefaults) -> ShortcutRecording {
        ShortcutRecording(store: makeStore(scratch))
    }

    @Test func aFreeShortcutIsKeptAtOnce() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.start(newItem)
        #expect(recording.isRecording(newItem))
        recording.record(CommandShortcut("j", [.command, .option]), for: newItem)
        #expect(!recording.isRecording(newItem))
        #expect(recording.notice == nil)
        #expect(recording.store.shortcut(for: newItem) == CommandShortcut("j", [.command, .option]))
    }

    @Test func aShortcutAnotherCommandHoldsAsksFirstAndChangesNothingUntilReplaced() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.start(newItem)
        recording.record(CommandShortcut("o"), for: newItem)
        #expect(recording.notice == .replace(CommandShortcut("o"), on: .command(newItem), holder: .command(open)))
        #expect(recording.notice?.title == Words.replaceTitle)
        #expect(recording.notice?.message == Words.replaceMessage(holder: "Open", keys: "⌘O"))
        #expect(recording.store.shortcut(for: newItem) == CommandShortcut("n"))
        #expect(recording.store.shortcut(for: open) == CommandShortcut("o"))
        recording.confirmReplace()
        #expect(recording.notice == nil)
        #expect(recording.store.shortcut(for: newItem) == CommandShortcut("o"))
        #expect(recording.store.shortcut(for: open) == nil)
    }

    @Test func decliningTheReplacementLeavesBothCommandsAsTheyWere() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.record(CommandShortcut("o"), for: newItem)
        recording.dismissNotice()
        #expect(recording.notice == nil)
        #expect(recording.store.shortcut(for: newItem) == CommandShortcut("n"))
        #expect(recording.store.shortcut(for: open) == CommandShortcut("o"))
        #expect(!recording.store.hasChanges)
    }

    @Test func aShortcutTheMacKeepsGetsNoAlertAndTheFieldGoesOnRecording() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.start(newItem)
        recording.record(CommandShortcut("q"), for: newItem)
        #expect(recording.notice == nil)
        #expect(recording.isRecording(newItem))
        #expect(
            recording.line(for: .command(newItem))
                == .init(text: "The Mac uses ⌘Q to quit an app.", isError: false))
        #expect(!recording.store.hasChanges)
        recording.record(CommandShortcut("j", [.command, .option]), for: newItem)
        #expect(recording.line(for: .command(newItem)) == nil)
        #expect(!recording.isRecording(newItem))
        #expect(recording.store.shortcut(for: newItem) == CommandShortcut("j", [.command, .option]))
    }

    @Test func escapeAfterAReservedKeyLeavesTheShortcutAndTheLineGone() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.start(newItem)
        recording.record(CommandShortcut("q"), for: newItem)
        recording.stop()
        #expect(recording.line(for: .command(newItem)) == nil)
        #expect(recording.store.shortcut(for: newItem) == CommandShortcut("n"))
    }

    @Test func aQuestionHoldsOffAnyOtherRecordingUntilItIsAnswered() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.record(CommandShortcut("o"), for: newItem)
        recording.start(search)
        #expect(!recording.isRecording(search))
    }

    @Test func clearingGivesTheCommandNoShortcut() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.start(newItem)
        recording.clear(newItem)
        #expect(!recording.isRecording(newItem))
        #expect(recording.store.shortcut(for: newItem) == nil)
    }

    @Test func stoppingLeavesTheShortcutAlone() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.start(newItem)
        recording.stop()
        #expect(!recording.isRecording(newItem))
        #expect(recording.store.shortcut(for: newItem) == CommandShortcut("n"))
    }
}

@MainActor
struct RecordingKeysTests {
    private func mouseDown() throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
    }

    @Test func aClickWhileRecordingStopsItAndTheClickGoesNoFurther() throws {
        var stops = 0
        let taken = RecordingKeys.respond(to: try mouseDown(), stop: { stops += 1 }, clear: {}, record: { _ in })
        #expect(stops == 1)
        // Left to go on, the click would reach the field's button and start recording again.
        #expect(taken)
    }

    @Test func aShortcutIsRecordedAndNoOtherKeyIsSeenByTheWindow() throws {
        var recorded: [CommandShortcut] = []
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0,
                context: nil, characters: "n", charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45))
        let taken = RecordingKeys.respond(to: event, stop: {}, clear: {}, record: { recorded.append($0) })
        #expect(recorded == [CommandShortcut("n")])
        #expect(taken)
    }

    @Test func escapeStopsAndDeleteClears() throws {
        var stops = 0
        var clears = 0
        func key(_ code: UInt16) throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
        }
        #expect(RecordingKeys.respond(to: try key(53), stop: { stops += 1 }, clear: { clears += 1 }, record: { _ in }))
        #expect(RecordingKeys.respond(to: try key(51), stop: { stops += 1 }, clear: { clears += 1 }, record: { _ in }))
        #expect(stops == 1)
        #expect(clears == 1)
    }
}

@MainActor
struct ShortcutFilterTests {
    @Test func theSearchFieldFiltersByNameAndByKeysAsYouType() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        #expect(store.sections(matching: "").flatMap(\.commands).count == 5)
        #expect(store.sections(matching: "  ").flatMap(\.commands).count == 5)
        #expect(store.sections(matching: "sear").flatMap(\.commands) == [search])
        #expect(store.sections(matching: "SEAR").flatMap(\.commands) == [search])
        #expect(store.sections(matching: "⇧⌘F").flatMap(\.commands) == [search])
        #expect(store.sections(matching: "⌘ O").flatMap(\.commands) == [open])
        #expect(store.sections(matching: "nothing like it").isEmpty)
        #expect(store.sections(matching: "sear").map(\.menu) == [.go])
    }

    @Test func theAnywhereActionsAreFilteredToo() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        #expect(store.actions(matching: "") == [.showApp, .searchItems])
        #expect(store.actions(matching: "show") == [.showApp])
        #expect(store.actions(matching: "zzz").isEmpty)
        store.anywhere.set(CommandShortcut("k", [.command, .option]), for: .searchItems)
        #expect(store.actions(matching: "⌥⌘K") == [.searchItems])
    }
}

@MainActor
struct AnywhereShortcutTests {
    private func make(_ scratch: ScratchDefaults, _ registrar: FakeRegistrar) -> AnywhereShortcuts {
        AnywhereShortcuts(registrar: registrar, defaults: scratch.defaults)
    }

    private let hotKey = CommandShortcut("m", [.command, .option])

    @Test func everyActionIsOffUntilSet() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let anywhere = make(scratch, registrar)
        anywhere.activate()
        #expect(AnywhereShortcut.allCases.allSatisfy { anywhere.shortcut(for: $0) == nil })
        #expect(registrar.held.isEmpty)
        #expect(!anywhere.hasChanges)
    }

    @Test func aSetShortcutIsRegisteredAndPressingItRunsTheAction() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let anywhere = make(scratch, registrar)
        var performed: [AnywhereShortcut] = []
        anywhere.perform = { performed.append($0) }
        #expect(anywhere.set(hotKey, for: .showApp) == nil)
        #expect(anywhere.shortcut(for: .showApp) == hotKey)
        #expect(registrar.heldShortcuts == [hotKey])
        registrar.press(hotKey)
        #expect(performed == [.showApp])
    }

    @Test func changingOrClearingTakesTheOldShortcutBack() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let anywhere = make(scratch, registrar)
        anywhere.set(hotKey, for: .showApp)
        let other = CommandShortcut("j", [.command, .option])
        anywhere.set(other, for: .showApp)
        #expect(registrar.heldShortcuts == [other])
        anywhere.set(nil, for: .showApp)
        #expect(registrar.held.isEmpty)
        #expect(anywhere.shortcut(for: .showApp) == nil)
        #expect(!anywhere.hasChanges)
        #expect(make(scratch, FakeRegistrar()).hasChanges == false)
    }

    @Test func aShortcutAnotherAppHoldsIsRefusedAndLeavesTheFieldEmpty() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        registrar.refused[hotKey] = .heldByAnotherApp
        let anywhere = make(scratch, registrar)
        anywhere.set(CommandShortcut("j", [.command, .option]), for: .showApp)
        #expect(anywhere.set(hotKey, for: .showApp) == .heldByAnotherApp)
        #expect(anywhere.shortcut(for: .showApp) == nil)
        #expect(anywhere.refusals[.showApp] == .heldByAnotherApp)
        #expect(registrar.held.isEmpty)
        // A refused choice is not kept, so the next launch does not try it.
        let next = FakeRegistrar()
        let again = make(scratch, next)
        again.activate()
        #expect(next.held.isEmpty)
        // A later success clears the refusal.
        registrar.refused[hotKey] = nil
        #expect(anywhere.set(hotKey, for: .showApp) == nil)
        #expect(anywhere.refusals[.showApp] == nil)
    }

    @Test func choicesAreKeptOnThisMacAndRegisteredAgainAtLaunch() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        make(scratch, FakeRegistrar()).set(hotKey, for: .searchItems)
        let registrar = FakeRegistrar()
        let anywhere = make(scratch, registrar)
        #expect(anywhere.shortcut(for: .searchItems) == nil)
        anywhere.activate()
        #expect(anywhere.shortcut(for: .searchItems) == hotKey)
        #expect(registrar.heldShortcuts == [hotKey])
    }

    @Test func aChoiceAnotherAppHoldsAtLaunchStaysChosenAndIsTriedAtTheNextLaunch() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        make(scratch, FakeRegistrar()).set(hotKey, for: .showApp)
        let busy = FakeRegistrar()
        busy.refused[hotKey] = .heldByAnotherApp
        let first = make(scratch, busy)
        first.activate()
        #expect(first.shortcut(for: .showApp) == nil)
        #expect(first.refusals[.showApp] == .heldByAnotherApp)
        let free = FakeRegistrar()
        let second = make(scratch, free)
        second.activate()
        #expect(second.shortcut(for: .showApp) == hotKey)
    }

    @Test func restoringDefaultsTakesEveryShortcutBack() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let store = makeStore(scratch, registrar: registrar)
        store.anywhere.set(hotKey, for: .showApp)
        store.set(CommandShortcut("j"), for: newItem)
        #expect(store.hasChanges)
        store.restoreDefaults()
        #expect(registrar.held.isEmpty)
        #expect(store.anywhere.shortcut(for: .showApp) == nil)
        #expect(store.shortcut(for: newItem) == CommandShortcut("n"))
        #expect(!store.hasChanges)
    }

    @Test func storedChoicesThatCannotBeReadAreIgnored() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        scratch.defaults.set(Data("not json".utf8), forKey: AnywhereShortcuts.storageKey)
        let registrar = FakeRegistrar()
        make(scratch, registrar).activate()
        #expect(registrar.held.isEmpty)
    }
}

@MainActor
struct AnywhereRecordingTests {
    private let hotKey = CommandShortcut("m", [.command, .option])

    private func make(_ scratch: ScratchDefaults, _ registrar: FakeRegistrar) -> ShortcutRecording {
        ShortcutRecording(store: makeStore(scratch, registrar: registrar))
    }

    @Test func recordingAFreeKeySetsTheActionsShortcut() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let recording = make(scratch, registrar)
        recording.start(.anywhere(.showApp))
        recording.record(hotKey, for: .anywhere(.showApp))
        #expect(!recording.isRecording(.anywhere(.showApp)))
        #expect(recording.store.shortcut(for: .anywhere(.showApp)) == hotKey)
        #expect(registrar.heldShortcuts == [hotKey])
    }

    @Test func aKeyAnotherAppHoldsShowsTheNeedsYouLineAndLeavesTheFieldEmpty() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        registrar.refused[hotKey] = .heldByAnotherApp
        let recording = make(scratch, registrar)
        recording.start(.anywhere(.showApp))
        recording.record(hotKey, for: .anywhere(.showApp))
        #expect(recording.store.shortcut(for: .anywhere(.showApp)) == nil)
        #expect(
            recording.line(for: .anywhere(.showApp)) == .init(text: "Another app uses this shortcut.", isError: true))
        #expect(!recording.isRecording(.anywhere(.showApp)))
        // The line stays until the Mac accepts another shortcut.
        recording.start(.anywhere(.showApp))
        registrar.refused[hotKey] = nil
        recording.record(hotKey, for: .anywhere(.showApp))
        #expect(recording.line(for: .anywhere(.showApp)) == nil)
        #expect(recording.store.shortcut(for: .anywhere(.showApp)) == hotKey)
    }

    @Test func aKeyTheMacKeepsInItsOwnListGivesAQuietLineAndKeepsRecording() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        registrar.refused[hotKey] = .keptByTheMac
        let recording = make(scratch, registrar)
        recording.start(.anywhere(.searchItems))
        recording.record(hotKey, for: .anywhere(.searchItems))
        #expect(recording.notice == nil)
        #expect(recording.isRecording(.anywhere(.searchItems)))
        #expect(recording.line(for: .anywhere(.searchItems))?.isError == false)
        #expect(recording.store.shortcut(for: .anywhere(.searchItems)) == nil)
    }

    @Test func aReservedKeyIsRefusedForAnActionWithoutTouchingTheMac() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let recording = make(scratch, registrar)
        recording.start(.anywhere(.showApp))
        recording.record(CommandShortcut("q"), for: .anywhere(.showApp))
        #expect(recording.line(for: .anywhere(.showApp))?.text == "The Mac uses ⌘Q to quit an app.")
        #expect(registrar.held.isEmpty)
    }

    @Test func aKeyACommandHoldsAsksAndReplacingLeavesTheCommandWithNone() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let recording = make(scratch, registrar)
        recording.record(CommandShortcut("o"), for: .anywhere(.showApp))
        #expect(recording.notice == .replace(CommandShortcut("o"), on: .anywhere(.showApp), holder: .command(open)))
        #expect(registrar.held.isEmpty)
        recording.confirmReplace()
        #expect(recording.store.shortcut(for: open) == nil)
        #expect(recording.store.shortcut(for: .anywhere(.showApp)) == CommandShortcut("o"))
    }

    @Test func aCommandCannotTakeAKeyAnActionHoldsWithoutAsking() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let recording = make(scratch, registrar)
        recording.record(hotKey, for: .anywhere(.showApp))
        recording.record(hotKey, for: newItem)
        #expect(recording.notice == .replace(hotKey, on: .command(newItem), holder: .anywhere(.showApp)))
        recording.confirmReplace()
        #expect(registrar.held.isEmpty)
        #expect(recording.store.shortcut(for: .anywhere(.showApp)) == nil)
        #expect(recording.store.shortcut(for: newItem) == hotKey)
    }

    @Test func replacingAnActionsKeyWithAnotherActionMovesItAcrossWithoutAClash() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let recording = make(scratch, registrar)
        recording.record(hotKey, for: .anywhere(.showApp))
        recording.record(hotKey, for: .anywhere(.searchItems))
        #expect(recording.notice != nil)
        recording.confirmReplace()
        #expect(recording.store.shortcut(for: .anywhere(.showApp)) == nil)
        #expect(recording.store.shortcut(for: .anywhere(.searchItems)) == hotKey)
        #expect(registrar.heldShortcuts == [hotKey])
    }

    @Test func clearingAnActionTakesItsShortcutBack() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let registrar = FakeRegistrar()
        let recording = make(scratch, registrar)
        recording.record(hotKey, for: .anywhere(.showApp))
        recording.clear(.anywhere(.showApp))
        #expect(registrar.held.isEmpty)
        #expect(recording.store.shortcut(for: .anywhere(.showApp)) == nil)
    }
}

@MainActor
struct HeldModifiersTests {
    @Test func aChangeOfModifiersIsShownAndPassesOn() throws {
        var shown: [CommandModifiers] = []
        let event = try #require(
            NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: [.control, .option], timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                keyCode: 59))
        let taken = RecordingKeys.respond(
            to: event, stop: {}, clear: {}, record: { _ in }, modifiers: { shown.append($0) })
        #expect(shown == [[.control, .option]])
        #expect(!taken)
    }
}

@MainActor
struct KeyCodeTests {
    @Test func keysWithNoLetterHaveTheirOwnCodes() {
        #expect(KeyCodes.code(for: " ") == 49)
        #expect(KeyCodes.code(for: "\u{F704}") == 122)
        #expect(KeyCodes.code(for: "\u{F70F}") == 111)
        #expect(KeyCodes.code(for: "\u{F702}") == 123)
    }

    @Test func aLetterOnTheKeyboardInUseHasACode() {
        #expect(KeyCodes.code(for: "m") != nil)
        #expect(KeyCodes.code(for: "\u{1F600}") == nil)
    }
}
