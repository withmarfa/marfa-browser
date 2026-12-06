import Foundation
import Marfa

/// A link to one item, in either form Marfa writes: the app link (`marfa://<instance>/<item>`) or the web link
/// (`<origin>/i/<item>`).
///
/// The package's own parsers read the text, so nothing here decides what a valid link is.
enum ItemLink: Hashable, Sendable {
    case app(ItemAppLink)
    case web(ItemWebLink)

    init?(_ url: URL) {
        if let link = ItemAppLink(url) {
            self = .app(link)
        } else if let link = ItemWebLink(url) {
            self = .web(link)
        } else {
            return nil
        }
    }

    var itemID: String {
        switch self {
        case .app(let link): link.itemID
        case .web(let link): link.itemID
        }
    }

    /// Whether the link names the Marfa the app has open: by instance ID for an app link, and by origin for a web link,
    /// which carries no instance ID.
    func names(instanceID: String, address: URL) -> Bool {
        switch self {
        case .app(let link): link.instanceID == instanceID.lowercased()
        case .web(let link): link.origin == Self.origin(of: address)
        }
    }

    /// The address's origin as ``ItemWebLink`` writes it: `scheme://host[:port]` in lowercase, with the scheme's own port
    /// left out.
    static func origin(of address: URL) -> String? {
        guard let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = address.host(percentEncoded: true)?.lowercased(), !host.isEmpty
        else { return nil }
        let defaultPort = scheme == "https" ? 443 : 80
        let shownHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        guard let port = address.port, port != defaultPort else { return "\(scheme)://\(shownHost)" }
        return "\(scheme)://\(shownHost):\(port)"
    }
}
