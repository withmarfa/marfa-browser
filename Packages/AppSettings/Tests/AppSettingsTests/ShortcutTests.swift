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

@MainActor
private func makeStore(_ scratch: ScratchDefaults) -> ShortcutStore {
    ShortcutStore(
        catalog: CommandCatalog([newItem, open, bare, search, loose], [.settings]), defaults: scratch.defaults)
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
        #expect(store.verdict(of: CommandShortcut("o"), for: newItem) == .taken(by: open))
        #expect(store.verdict(of: CommandShortcut("o"), for: open) == .free)
        #expect(store.verdict(of: CommandShortcut("k"), for: newItem) == .free)
    }

    @Test func aShortcutAChangedCommandLeftIsFreeAgain() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(CommandShortcut("j"), for: open)
        #expect(store.verdict(of: CommandShortcut("o"), for: newItem) == .free)
        #expect(store.verdict(of: CommandShortcut("j"), for: newItem) == .taken(by: open))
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
        #expect(recording.notice == .replace(CommandShortcut("o"), on: newItem, holder: open))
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

    @Test func aShortcutTheMacKeepsIsRefusedAndNothingChanges() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let recording = make(scratch)
        recording.record(CommandShortcut("q"), for: newItem)
        #expect(recording.notice == .reserved(CommandShortcut("q"), purpose: ReservedShortcut.quit.purpose))
        #expect(recording.notice?.title == Words.reservedTitle(keys: "⌘Q"))
        #expect(!recording.store.hasChanges)
        recording.confirmReplace()
        #expect(!recording.store.hasChanges)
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
struct ShortcutMenuTests {
    @Test func aMenuItemAnswersToTheDefaultUntilTheShortcutIsChanged() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        #expect(store.keyboardShortcut(for: newItem) == KeyboardShortcut("n", modifiers: .command))
        #expect(store.keyboardShortcut(for: search) == KeyboardShortcut("f", modifiers: [.command, .shift]))
        #expect(store.keyboardShortcut(for: bare) == nil)
    }

    @Test func aMenuItemAnswersToTheShortcutThePersonSet() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(CommandShortcut("j", [.command, .option]), for: newItem)
        store.set(CommandShortcut("g", .control), for: bare)
        #expect(store.keyboardShortcut(for: newItem) == KeyboardShortcut("j", modifiers: [.command, .option]))
        #expect(store.keyboardShortcut(for: bare) == KeyboardShortcut("g", modifiers: .control))
    }

    @Test func aMenuItemThePersonGaveNoShortcutHasNone() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let store = makeStore(scratch)
        store.set(nil, for: open)
        #expect(store.keyboardShortcut(for: open) == nil)
    }

    @Test func aShortcutThePersonSetIsSeenByAMenuMadeLater() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        makeStore(scratch).set(CommandShortcut("j"), for: open)
        #expect(makeStore(scratch).keyboardShortcut(for: open) == KeyboardShortcut("j", modifiers: .command))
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
