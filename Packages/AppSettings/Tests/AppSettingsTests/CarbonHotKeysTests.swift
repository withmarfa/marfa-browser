import BrowserCore
import Foundation
import Testing

@testable import AppSettings

/// Stands in for the Mac under ``CarbonHotKeys``: a key's code is its character's, a key the layout cannot type has
/// none, and a layout change calls the watch only once ``CarbonHotKeys`` has set one.
@MainActor
private final class FakeHotKeySystem: HotKeySystem {
    /// The characters the layout in use cannot type.
    var untypable: Set<Character> = []
    /// The key codes the Mac holds for this app now, by registration.
    private(set) var held: [UInt32: UInt32] = [:]
    private var layoutWatch: (@MainActor () -> Void)?

    var watchesLayout: Bool { layoutWatch != nil }

    func code(for key: Character) -> UInt32? {
        guard !untypable.contains(key), let scalar = key.unicodeScalars.first else { return nil }
        return scalar.value
    }

    func keepsForItself(code: UInt32, modifiers: UInt32) -> Bool { false }

    func register(code: UInt32, modifiers: UInt32, id: UInt32) throws(HotKeyRefusal) {
        held[id] = code
    }

    func unregister(id: UInt32) {
        held[id] = nil
    }

    func installHandler(_ fire: @escaping @MainActor (UInt32) -> Void) throws(HotKeyRefusal) {}

    func watchLayout(_ changed: @escaping @MainActor () -> Void) {
        layoutWatch = changed
    }

    /// Switches to a layout that cannot type `untypable`.
    func changeLayout(untypable: Set<Character>) {
        self.untypable = untypable
        layoutWatch?()
    }
}

/// The registrar the app uses follows the keyboard layout for every choice, held or lost.
@MainActor
struct CarbonHotKeysLayoutTests {
    private let hotKey = CommandShortcut("m", [.command, .option])

    @Test func aLoneShortcutLostOnOneLayoutComesBackOnTheNext() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let system = FakeHotKeySystem()
        let anywhere = AnywhereShortcuts(registrar: CarbonHotKeys(system: system), defaults: scratch.defaults)
        anywhere.activate()
        #expect(anywhere.set(hotKey, for: .quickAdd) == nil)
        #expect(system.held.count == 1)

        system.changeLayout(untypable: ["m"])
        #expect(anywhere.shortcut(for: .quickAdd) == nil)
        #expect(anywhere.refusals[.quickAdd] == .unavailable)
        #expect(system.held.isEmpty)

        system.changeLayout(untypable: [])
        #expect(anywhere.shortcut(for: .quickAdd) == hotKey)
        #expect(anywhere.refusals[.quickAdd] == nil)
        #expect(system.held.count == 1)
    }

    @Test func aShortcutRefusedAtLaunchComesBackOnALayoutChange() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        AnywhereShortcuts(registrar: FakeRegistrar(), defaults: scratch.defaults).set(hotKey, for: .searchItems)
        let system = FakeHotKeySystem()
        system.untypable = ["m"]
        let launched = AnywhereShortcuts(registrar: CarbonHotKeys(system: system), defaults: scratch.defaults)
        launched.activate()
        #expect(launched.refusals[.searchItems] == .unavailable)
        #expect(system.watchesLayout)

        system.changeLayout(untypable: [])
        #expect(launched.shortcut(for: .searchItems) == hotKey)
        #expect(launched.refusals[.searchItems] == nil)
        #expect(system.held.count == 1)
    }

    @Test func aLayoutChangeWhileSuspendedAsksForNothingUntilTheResume() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let system = FakeHotKeySystem()
        let anywhere = AnywhereShortcuts(registrar: CarbonHotKeys(system: system), defaults: scratch.defaults)
        anywhere.activate()
        anywhere.set(hotKey, for: .showApp)
        anywhere.suspend()
        #expect(system.held.isEmpty)

        system.changeLayout(untypable: [])
        #expect(system.held.isEmpty)

        anywhere.resume()
        #expect(anywhere.shortcut(for: .showApp) == hotKey)
        #expect(system.held.count == 1)
    }
}
