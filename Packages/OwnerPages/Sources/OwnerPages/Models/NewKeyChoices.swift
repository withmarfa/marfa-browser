import Foundation
import MarfaAPI

/// The owner work a new key may do besides reaching items, as the New Key sheet offers it.
enum KeyOwnerTasks: Hashable, Sendable, CaseIterable {
    case none
    case backups
    case settings
    case webhooks
    case activity
    case all

    /// The permissions the choice gives, of those the owner's sign-in may give.
    func permissions(grantable: [KeyPermission]) -> Set<KeyPermission> {
        let wanted: [KeyPermission] =
            switch self {
            case .none: []
            case .backups: [.backupsManage]
            case .settings: [.configManage]
            case .webhooks: [.webhooksManage]
            case .activity: [.auditRead]
            case .all: grantable
            }
        return Set(wanted).intersection(grantable)
    }

    /// The choices the owner's sign-in can give: each one only when it gives something.
    static func offered(grantable: [KeyPermission]) -> [KeyOwnerTasks] {
        allCases.filter { $0 == .none || !$0.permissions(grantable: grantable).isEmpty }
    }
}

/// When a new key stops working.
enum KeyExpiry: Hashable, Sendable, CaseIterable {
    case days30
    case days90
    case year
    case never

    func date(from now: Date, in calendar: Calendar = .current) -> Date? {
        switch self {
        case .days30: calendar.date(byAdding: .day, value: 30, to: now)
        case .days90: calendar.date(byAdding: .day, value: 90, to: now)
        case .year: calendar.date(byAdding: .year, value: 1, to: now)
        case .never: nil
        }
    }
}

/// What the owner chose in the New Key sheet.
///
/// The source follows the label until the owner types one, so a label alone is enough to create a key.
struct NewKeyChoices: Hashable, Sendable {
    var label = ""
    /// The source the owner typed, or `nil` while it follows the label.
    var typedSource: String?
    var items: AccessLevel = .read
    /// The one item type the key reaches, or `nil` for every type.
    var itemType: String?
    var links: AccessLevel = .read
    var profile: AccessLevel = .none
    var ownerTasks: KeyOwnerTasks = .none
    var expiry: KeyExpiry = .days90

    init() {}

    var isEmpty: Bool { self == NewKeyChoices() }

    var trimmedLabel: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The source the key's writes carry.
    var source: String {
        if let typedSource { return typedSource.trimmingCharacters(in: .whitespacesAndNewlines) }
        let slug = Self.slug(trimmedLabel)
        return slug.isEmpty ? trimmedLabel : slug
    }

    /// The label in lower case, with each run of other characters as one hyphen.
    static func slug(_ label: String) -> String {
        var slug = ""
        var pendingHyphen = false
        for character in label.lowercased() {
            if character.isLetter || character.isNumber {
                if pendingHyphen, !slug.isEmpty { slug.append("-") }
                slug.append(character)
                pendingHyphen = false
            } else {
                pendingHyphen = true
            }
        }
        return slug
    }

    /// Every type the owner sees, their saved views included, without the ones apps keep for themselves.
    ///
    /// `*` alone would match Marfa's own types too, which no app's sign-in holds, so the Marfa would refuse the key.
    private static func allTypes(_ level: AccessLevel) -> [String: AccessLevel] {
        ["*": level, "system.view": level, "system.*": .none, "marfa.*": .none, "app.*": .none]
    }

    /// The key these choices make, with every family named so it holds only what the owner chose.
    ///
    /// Metadata stays empty: it is the right to register item and edge types, which the sheet does not offer.
    func draft(now: Date, grantable: [KeyPermission]) -> NewKeyDraft {
        var draft = NewKeyDraft()
        draft.label = trimmedLabel
        draft.source = source
        draft.permissions = ownerTasks.permissions(grantable: grantable)
        draft.reach.types = itemType.map { [$0: items] } ?? Self.allTypes(items)
        draft.reach.edges = ["*": links]
        draft.reach.profile = ["*": profile]
        draft.expiresAt = expiry.date(from: now)
        return draft
    }
}
