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
@MainActor
public final class CarbonHotKeys: HotKeyRegistering {
    private static let signature: OSType = 0x4D42_484B  // "MBHK"

    private var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1
    private var handlerReference: EventHandlerRef?

    /// Registers nothing until the first shortcut.
    public init() {}

    public func register(_ shortcut: CommandShortcut, handler: @escaping @MainActor () -> Void) throws(HotKeyRefusal)
        -> HotKeyToken
    {
        guard let code = KeyCodes.code(for: shortcut.key) else { throw .unavailable }
        let modifiers = Self.carbonModifiers(of: shortcut.modifiers)
        if SystemHotKeys.holds(code: code, modifiers: modifiers) { throw .keptByTheMac }
        try installHandler()

        let id = nextID
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            code, modifiers, EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &reference)
        guard status == noErr, let reference else {
            throw status == OSStatus(eventHotKeyExistsErr) ? .heldByAnotherApp : .unavailable
        }
        nextID += 1
        references[id] = reference
        handlers[id] = handler
        return HotKeyToken(id)
    }

    public func unregister(_ token: HotKeyToken) {
        if let reference = references.removeValue(forKey: token.value) { UnregisterEventHotKey(reference) }
        handlers[token.value] = nil
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    private static func carbonModifiers(of modifiers: CommandModifiers) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    /// Installs the one handler for every key press this app registered, once.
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
    }
}

/// The shortcuts the Mac keeps for itself in System Settings, Keyboard.
private enum SystemHotKeys {
    static func holds(code: UInt32, modifiers: UInt32) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else {
            return false
        }
        let mask = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        return entries.contains { entry in
            guard (entry[kHISymbolicHotKeyEnabled as String] as? Bool) ?? false,
                let entryCode = entry[kHISymbolicHotKeyCode as String] as? Int,
                let entryModifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int
            else { return false }
            return UInt32(entryCode) == code && UInt32(truncatingIfNeeded: entryModifiers) & mask == modifiers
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
                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, characters.count, &length, &characters)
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
