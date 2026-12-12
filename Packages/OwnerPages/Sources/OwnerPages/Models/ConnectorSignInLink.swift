import Foundation

/// Whether a sign-in address a connector's server gives may be opened in the browser.
///
/// The address comes from the server, so only a secure web address with a host opens: `https`, with a non-empty host.
/// Any other scheme (`http`, `file`, `javascript`) or a missing host is refused.
enum ConnectorSignInLink {
    static func opens(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host(), !host.isEmpty else { return false }
        return true
    }
}
