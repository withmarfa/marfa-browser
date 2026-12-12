import AppKit
import Foundation
import MarfaAPI
import Observation

/// The Copy button of a new key's value: it puts the value on the pasteboard and shows Copied for a moment.
///
/// It keeps no copy of the value: the value goes to `write` and nowhere else.
@MainActor @Observable
final class KeyCopy {
    private(set) var copied = false
    @ObservationIgnored private let hold: Duration
    @ObservationIgnored private let write: @MainActor (String) -> Void
    @ObservationIgnored private var reset: Task<Void, Never>?

    /// - Parameters:
    ///   - hold: How long Copied shows.
    ///   - write: Puts the value on the pasteboard.
    init(hold: Duration, write: @escaping @MainActor (String) -> Void = KeyCopy.pasteboard) {
        self.hold = hold
        self.write = write
    }

    func copy(_ value: String) {
        write(value)
        copied = true
        reset?.cancel()
        let hold = hold
        reset = Task { [weak self] in
            try? await Task.sleep(for: hold)
            guard !Task.isCancelled else { return }
            self?.copied = false
        }
    }

    /// Puts `value` on the general pasteboard as plain text, in place of what was there, marked concealed and transient
    /// (nspasteboard.org) so clipboard managers do not keep it, and kept off Universal Clipboard so it stays on this Mac.
    static func pasteboard(_ value: String) {
        write(value, to: NSPasteboard.general)
    }

    static let concealedTypes: [NSPasteboard.PasteboardType] = [
        NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
    ]

    static func write(_ value: String, to pasteboard: NSPasteboard) {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(value, forType: .string)
        for type in concealedTypes { pasteboard.setData(Data(), forType: type) }
    }
}

/// What a key keeps when the owner gives it less access: each family capped at a level no higher than it holds now.
///
/// Items cap only the key's item types. Extensions and metadata, which registers item and edge types, stay as they are,
/// since the sheet does not show them. Every entry the key denies is carried forward, so the Marfa counts the change as
/// a narrowing.
struct KeyNarrowing: Hashable {
    let key: APIKey
    var items: AccessLevel
    var links: AccessLevel
    var profile: AccessLevel
    /// Whether the key keeps its owner permissions; with `false`, it loses them all.
    var keepsTasks = true

    init(key: APIKey) {
        self.key = key
        items = Self.most(key.typePermissions)
        links = Self.most(key.edgePermissions)
        profile = Self.most(key.profilePermissions)
    }

    /// The most a family reaches anywhere in it.
    static func most(_ family: [String: AccessLevel]) -> AccessLevel {
        family.values.max { rank($0) < rank($1) } ?? .none
    }

    /// The levels a family can be capped at: the one it holds, and each below it.
    static func levels(upTo level: AccessLevel) -> [AccessLevel] {
        switch level {
        case .write: [.write, .read, .none]
        case .read: [.read, .none]
        case .none: [.none]
        case .other: [level, .read, .none]
        }
    }

    private static func rank(_ level: AccessLevel) -> Int {
        switch level {
        case .none: 0
        case .read: 1
        case .write, .other: 2
        }
    }

    /// The family with each entry lowered to `cap` where it is above it; a cap at the top leaves it as it is.
    static func capped(_ family: [String: AccessLevel], at cap: AccessLevel) -> [String: AccessLevel] {
        guard rank(cap) < rank(.write) else { return family }
        return family.mapValues { rank($0) > rank(cap) ? cap : $0 }
    }

    var reach: KeyReach {
        var reach = KeyReach(key)
        reach.types = Self.capped(reach.types, at: items)
        reach.edges = Self.capped(reach.edges, at: links)
        reach.profile = Self.capped(reach.profile, at: profile)
        return reach
    }

    /// The owner permissions the key keeps, or `nil` to leave them as they are.
    var permissions: [KeyPermission]? { keepsTasks ? nil : [] }

    /// Whether the choices take anything away.
    var takesAway: Bool {
        reach != KeyReach(key) || (!keepsTasks && !key.permissions.isEmpty)
    }
}
