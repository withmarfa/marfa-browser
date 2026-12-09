import Foundation

/// A web address as a person typed it, read as the page Marfa saves as a bookmark.
public struct WebAddress: Hashable, Sendable {
    /// The address to save: `http` or `https`, its scheme and host in lowercase and an IDN host in Punycode, the rest
    /// as typed.
    public let url: URL

    /// Reads typed text as a web address, or `nil` where it is not one.
    ///
    /// The spaces and line breaks around it are dropped. Text with no `://` is read as an `https` address when its
    /// host has a dot in it or is `localhost`, so `example.com` is `https://example.com`.
    public init?(typed text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let bare = !text.contains("://")
        guard var parts = URLComponents(string: bare ? "https://" + text : text),
            let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = parts.encodedHost?.lowercased(), !host.isEmpty
        else { return nil }
        if bare {
            guard parts.user == nil, parts.password == nil, host.contains(".") || host == "localhost" else {
                return nil
            }
        }
        parts.scheme = scheme
        parts.encodedHost = host
        guard let url = parts.url else { return nil }
        self.url = url
    }

    /// The host to name the page by while it has no title, in Unicode and without a leading `www.`.
    public var name: String {
        let host = URLComponents(url: url, resolvingAgainstBaseURL: false)?.host ?? url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Every spelling of the address that names the same page: `http` or `https`, with or without a slash at the end
    /// of its path.
    public var spellings: [String] {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [url.absoluteString] }
        let path = parts.percentEncodedPath
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        var spellings: [String] = []
        for scheme in ["https", "http"] {
            for path in [trimmed, trimmed + "/"] {
                var spelling = parts
                spelling.scheme = scheme
                spelling.percentEncodedPath = path
                if let text = spelling.url?.absoluteString, !spellings.contains(text) { spellings.append(text) }
            }
        }
        return spellings
    }
}
