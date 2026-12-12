import Foundation

/// Whether an address the Marfa gives may be opened in the browser.
///
/// The address comes from the server, so only a secure web address with a host opens: `https`, with a non-empty host.
/// Any other scheme (`http`, `file`, `javascript`) or a missing host is refused.
enum ServerLink {
    /// Whether `url` is a secure web address with a host, such as a connector's sign-in at its service.
    static func opens(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host(), !host.isEmpty else { return false }
        return true
    }

    /// Whether `url` is a secure web address on the Marfa's own host, such as the page that adds a passkey, which works
    /// only there.
    static func opens(_ url: URL, onHost host: String) -> Bool {
        guard opens(url), let own = url.host() else { return false }
        return own.caseInsensitiveCompare(host) == .orderedSame
    }
}
