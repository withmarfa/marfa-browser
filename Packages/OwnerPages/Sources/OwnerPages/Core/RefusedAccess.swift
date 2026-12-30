import Marfa
import MarfaAPI

/// The access a refused call lacked, where the Marfa names it in its refusal's `grant`.
struct RefusedAccess: Hashable, Sendable {
    enum Kind: String, Sendable {
        case type, metadata, profile
        case edgeType = "edge_type"
        case itemDetails = "extension"
    }

    let kind: Kind
    /// What the grant's entry names, such as `core.note` or `app.*`; `*` is all of its kind.
    let name: String
    let level: AccessLevel

    /// Answers `nil` for a kind or a level this app doesn't know, whose scope then speaks for it.
    init?(_ grant: JSONObject?) {
        guard let kind = grant?["kind"]?.string.flatMap(Kind.init), let name = grant?["name"]?.string,
            let level = grant?["level"]?.string.map(AccessLevel.init(rawValue:)), level == .read || level == .write
        else { return nil }
        (self.kind, self.name, self.level) = (kind, name, level)
    }

    /// The scope an app asks for to be given this access.
    var scope: String { "\(pattern):\(level.rawValue)" }

    private var pattern: String {
        switch kind {
        case .type: name
        case .edgeType: "edge.\(name)"
        case .itemDetails: "extension.\(name)"
        case .metadata, .profile: name == "*" ? kind.rawValue : "\(kind.rawValue).\(name)"
        }
    }

    /// The access and its level, as the page where the owner allows an app words them.
    var words: String { Words.accessType(title, Words.level(level)) }

    private var title: String {
        switch (kind, name) {
        case (.type, "*"): return Words.accessItems.string
        case (.type, "user.*"): return Words.accessCustomTypes.string
        case (.type, "core.*"): return Words.accessBuiltInTypes.string
        case (.type, "common.*"): return Words.accessSharedTypes.string
        case (.type, "app.*"): return Words.accessAppsData.string
        case (.edgeType, "*"): return Words.accessLinks.string
        case (.itemDetails, "*"): return Words.accessItemDetails.string
        case (.itemDetails, _): return Words.accessDetailsUnder(name)
        case (.metadata, "*"): return Words.accessDefinitions.string
        case (.metadata, "types"): return Words.accessDataTypes.string
        case (.metadata, "edge_types"): return Words.accessRelationshipTypes.string
        case (.profile, "*"): return Words.keysProfile.string
        case (.profile, "name"): return Words.youName.string
        case (.profile, "username"): return Words.youUsername.string
        case (.profile, "email"): return Words.accessEmail.string
        case (.profile, "avatar"): return Words.accessAvatar.string
        default: break
        }
        guard name.hasSuffix(".*") else { return pattern }
        let root = String(name.dropLast(2))
        if kind == .edgeType { return Words.accessLinksUnder(root) }
        let parts = root.split(separator: ".")
        return parts.count == 2 && parts[0] == "app"
            ? Words.accessAppData(String(parts[1])) : Words.accessTypesUnder(root)
    }
}

extension OwnerAccess {
    /// The roots whose types `content` leaves out, and the ones that name no type.
    private static let outsideContent: Set<Substring> = [
        "*", "system", "marfa", "app", "edge", "extension", "metadata", "profile",
    ]

    /// Whether a credential that holds the access scope `held` may do what needs `wanted`, by the Marfa's rules.
    static func scope(_ held: String, covers wanted: String) -> Bool {
        guard let heldColon = held.lastIndex(of: ":"), let wantedColon = wanted.lastIndex(of: ":") else { return false }
        let level = held[heldColon...]
        guard level == wanted[wantedColon...] || (level == ":write" && wanted.hasSuffix(":read")) else { return false }
        let (pattern, name) = (held[..<heldColon], wanted[..<wantedColon])
        if pattern == name { return true }
        switch pattern {
        case "content": return !outsideContent.contains(name.prefix { $0 != "." })
        // The owner's username changes only by a scope that names it.
        case "metadata", "profile": return name.hasPrefix("\(pattern).") && wanted != "profile.username:write"
        default: return pattern.hasSuffix(".*") && name.hasPrefix(pattern.dropLast())
        }
    }
}
