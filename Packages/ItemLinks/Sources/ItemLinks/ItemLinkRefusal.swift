import Foundation
import Marfa

/// Why a link opens nothing, in the person's words.
public enum ItemLinkRefusal: Hashable, Sendable {
    /// The person has not signed in.
    case notSignedIn
    /// The copy could not be opened.
    case couldNotOpen
    /// The link names an item in another Marfa. The app shows one Marfa at a time.
    case otherMarfa
    /// The copy does not hold the item.
    case notFound
    /// The item is in the bin. The person chooses to look there; a link never takes them.
    case inBin
    /// The copy answered with an error, for this reason in the person's words.
    case couldNotRead(reason: String)
    /// The copy was still opening when the wait ran out.
    case stillOpening

    public var title: String { Words.cannotOpen.string }

    public var message: String {
        switch self {
        case .notSignedIn: Words.notSignedIn.string
        case .couldNotOpen: Words.couldNotOpen.string
        case .otherMarfa: Words.otherMarfa.string
        case .notFound: Words.notFound.string
        case .inBin: Words.inBin.string
        case .couldNotRead(let reason): Words.couldNotRead(reason: reason)
        case .stillOpening: Words.stillOpening.string
        }
    }
}

/// What a link does, once the app's standing and the copy's answer are known.
enum ItemLinkRoute: Equatable, Sendable {
    /// Opens the item.
    case open
    /// Waits for the copy to finish opening or filling.
    case wait
    /// Tells the person why nothing opens.
    case refuse(ItemLinkRefusal)

    /// What the standing alone decides, or `nil` when the copy must be asked what it holds.
    static func decide(_ link: ItemLink, standing: LinkStanding?) -> ItemLinkRoute? {
        switch standing {
        case nil, .notSignedIn?: return .refuse(.notSignedIn)
        case .failed?: return .refuse(.couldNotOpen)
        case .opening?: return .wait
        case .open(let instanceID, let address)?:
            return link.names(instanceID: instanceID, address: address) ? nil : .refuse(.otherMarfa)
        }
    }

    /// What the copy's answer decides.
    static func decide(held: LinkedItem) -> ItemLinkRoute {
        switch held {
        case .notHeld: .refuse(.notFound)
        case .stillFilling: .wait
        case .unreadable(let reason): .refuse(.couldNotRead(reason: reason))
        case .held(let state):
            switch state {
            case .active, .archived: .open
            case .trashed: .refuse(.inBin)
            case .revoked: .refuse(.notFound)
            }
        }
    }
}
