import BrowserCore
import Carbon
import Foundation

/// Registers shortcuts that work in any app, through the Mac's Carbon hot key calls.
///
/// macOS 27 has no AppKit or SwiftUI call for a shortcut that works in other apps. `RegisterEventHotKey` is the one
/// that needs no permission from the person and takes the key press for this app alone, so the key is not also typed
/// into the app in front. `NSEvent.addGlobalMonitorForEvents` would need the Accessibility permission and cannot take
/// the key.
///
/// Each shortcut is registered exclusively, so the Mac refuses one another app holds. The Mac's own symbolic hot keys
/// are refused too, since they act before any app sees the key. The app registers only while it runs and takes a
/// shortcut back when it is cleared or changed.
///
/// Carbon takes a key code, not a character, so each shortcut is registered again by the key that types its character
/// whenever the keyboard layout changes.
@MainActor
public final class CarbonHotKeys: HotKeyRegistering {
    private static let signature: OSType = 0x4D42_484B  // "MBHK"

    private struct Registration {
        let key: Character
        let modifiers: UInt32
        let handler: @MainActor () -> Void
    }

    private var registrations: [UInt32: Registration] = [:]
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1
    private var handlerReference: EventHandlerRef?
    private var layoutObserver: (any NSObjectProtocol)?

    public var layoutChanged: (@MainActor ([HotKeyToken: HotKeyRefusal]) -> Void)?

    /// Registers nothing until the first shortcut.
    public init() {}

    public func check(_ shortcut: CommandShortcut) throws(HotKeyRefusal) {
        guard let code = KeyCodes.code(for: shortcut.key) else { throw .unavailable }
        if SystemHotKeys.holds(code: code, modifiers: Self.carbonModifiers(of: shortcut.modifiers)) {
            throw .keptByTheMac
        }
    }

    public func register(_ shortcut: CommandShortcut, handler: @escaping @MainActor () -> Void) throws(HotKeyRefusal)
        -> HotKeyToken
    {
        try check(shortcut)
        let registration = Registration(
            key: shortcut.key, modifiers: Self.carbonModifiers(of: shortcut.modifiers), handler: handler)
        try installHandler()

        let id = nextID
        let reference = try Self.registerWithMac(registration, id: id)
        nextID += 1
        references[id] = reference
        registrations[id] = registration
        return HotKeyToken(id)
    }

    public func unregister(_ token: HotKeyToken) {
        if let reference = references.removeValue(forKey: token.value) { UnregisterEventHotKey(reference) }
        registrations[token.value] = nil
    }

    public func suspend() {
        for reference in references.values { UnregisterEventHotKey(reference) }
        references = [:]
    }

    public func resume() -> [HotKeyToken: HotKeyRefusal] {
        var lost: [HotKeyToken: HotKeyRefusal] = [:]
        for (id, registration) in registrations where references[id] == nil {
            do {
                references[id] = try Self.registerWithMac(registration, id: id)
            } catch {
                registrations[id] = nil
                lost[HotKeyToken(id)] = error
            }
        }
        return lost
    }

    /// Gives every registered shortcut back and asks the Mac for each again by the key that types it on the layout now in
    /// use. A suspended registrar does nothing: ``resume()`` reads the key codes afresh.
    private func followLayout() {
        guard !references.isEmpty else { return }
        var lost: [HotKeyToken: HotKeyRefusal] = [:]
        for (id, reference) in references {
            UnregisterEventHotKey(reference)
            references[id] = nil
            guard let registration = registrations[id] else { continue }
            do {
                references[id] = try Self.registerWithMac(registration, id: id)
            } catch {
                registrations[id] = nil
                lost[HotKeyToken(id)] = error
            }
        }
        layoutChanged?(lost)
    }

    private static func registerWithMac(_ registration: Registration, id: UInt32) throws(HotKeyRefusal)
        -> EventHotKeyRef
    {
        guard let code = KeyCodes.code(for: registration.key) else { throw .unavailable }
        if SystemHotKeys.holds(code: code, modifiers: registration.modifiers) { throw .keptByTheMac }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            code, registration.modifiers, EventHotKeyID(signature: signature, id: id), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &reference)
        guard status == noErr, let reference else {
            throw status == OSStatus(eventHotKeyExistsErr) ? .heldByAnotherApp : .unavailable
        }
        return reference
    }

    fileprivate func fire(_ id: UInt32) {
        registrations[id]?.handler()
    }

    private static func carbonModifiers(of modifiers: CommandModifiers) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    /// Installs the one handler for every key press this app registered, and the watch on the keyboard layout, once.
    ///
    /// The handler keeps this object alive for the life of the app, which is as long as the shortcuts work.
    private func installHandler() throws(HotKeyRefusal) {
        guard handlerReference == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let read = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard read == noErr else { return read }
                // The Mac delivers hot key events on the main thread.
                MainActor.assumeIsolated {
                    Unmanaged<CarbonHotKeys>.fromOpaque(userData).takeUnretainedValue().fire(id.id)
                }
                return noErr
            }, 1, &spec, Unmanaged.passRetained(self).toOpaque(), &handlerReference)
        guard status == noErr else { throw .unavailable }
        layoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.followLayout() }
        }
    }
}

/// The shortcuts the Mac keeps for itself in System Settings, Keyboard.
enum SystemHotKeys {
    private static let comparedModifiers = UInt32(cmdKey | shiftKey | optionKey | controlKey)

    /// The modifiers of a symbolic hot key as Carbon's `RegisterEventHotKey` states them.
    ///
    /// `kHISymbolicHotKeyModifiers` holds Carbon's own bits (⌘ 0x100, ⇧ 0x200, ⌥ 0x800, ⌃ 0x1000) and can add others, such
    /// as the Fn key's 0x20000, which a shortcut never has.
    static func carbonModifiers(ofSymbolic modifiers: Int) -> UInt32 {
        UInt32(truncatingIfNeeded: modifiers) & comparedModifiers
    }

    static func holds(code: UInt32, modifiers: UInt32) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else {
            return false
        }
        return entries.contains { entry in
            guard (entry[kHISymbolicHotKeyEnabled as String] as? Bool) ?? false,
                let entryCode = entry[kHISymbolicHotKeyCode as String] as? Int,
                let entryModifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int
            else { return false }
            return UInt32(entryCode) == code && carbonModifiers(ofSymbolic: entryModifiers) == modifiers
        }
    }
}

/// The virtual key code of the key that types a character on the keyboard in use.
enum KeyCodes {
    private static let named: [Character: UInt32] = [
        " ": 49, "\r": 36, "\t": 48, "\u{7F}": 51, "\u{F728}": 117,
        "\u{F702}": 123, "\u{F703}": 124, "\u{F701}": 125, "\u{F700}": 126,
    ]

    /// F1 to F12, which are `\u{F704}` on.
    private static let functionKeys: [UInt32] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

    static func code(for key: Character) -> UInt32? {
        if let code = named[key] { return code }
        if ShortcutRules.isFunctionKey(key), let value = key.unicodeScalars.first?.value {
            let index = Int(value - 0xF704)
            return functionKeys.indices.contains(index) ? functionKeys[index] : nil
        }
        guard key.unicodeScalars.count == 1, let scalar = key.unicodeScalars.first, scalar.value <= 0xFFFF,
            let layout = layoutData()
        else { return nil }
        let wanted = UniChar(scalar.value)
        return layout.withUnsafeBytes { bytes -> UInt32? in
            guard let base = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in 0..<128 as Range<UInt16> {
                var dead: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    base, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, characters.count, &length, &characters)
                if status == noErr, length == 1, characters[0] == wanted { return UInt32(code) }
            }
            return nil
        }
    }

    private static func layoutData() -> Data? {
        let source =
            TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        for candidate in [source, TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()] {
            if let pointer = TISGetInputSourceProperty(candidate, kTISPropertyUnicodeKeyLayoutData) {
                return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
            }
        }
        return nil
    }
}
