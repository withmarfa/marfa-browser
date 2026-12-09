import Foundation

/// Reads the title of a web page, for a bookmark's name.
enum PageTitle {
    /// The most characters of a title kept.
    static let longest = 300
    /// The most bytes of a page read while looking for its title.
    static let mostRead = 256 * 1024

    /// The page's title, or `nil` where the page cannot be reached, is not HTML or has none.
    ///
    /// It reads only as much of the page as it takes to find the end of the title.
    static func read(_ url: URL, session: URLSession) async -> String? {
        var request = URLRequest(url: address(toRead: url))
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (bytes, response) = try? await session.bytes(for: request),
            let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
            http.mimeType?.lowercased().contains("html") != false
        else { return nil }
        var data = Data()
        let end = Data("</title".utf8)
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= mostRead { break }
                if byte == UInt8(ascii: "e") || byte == UInt8(ascii: "E"),
                    data.suffix(end.count).lowercased() == end
                {
                    break
                }
            }
        } catch {
            return nil
        }
        return title(in: String(decoding: data, as: UTF8.self))
    }

    /// The address the title is read from: an `http` page's `https` spelling, since App Transport Security refuses
    /// a plain load from any host but this Mac's.
    static func address(toRead url: URL) -> URL {
        guard url.scheme?.lowercased() == "http", let host = url.host()?.lowercased(),
            host != "localhost", host != "127.0.0.1", host != "[::1]",
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        parts.scheme = "https"
        return parts.url ?? url
    }

    /// The text of the first `<title>` element in `html`, its entities decoded and its runs of spaces made one.
    static func title(in html: String) -> String? {
        guard let open = html.range(of: "<title", options: .caseInsensitive),
            let next = html[open.upperBound...].first, next == ">" || next.isWhitespace,
            let start = html[open.upperBound...].firstIndex(of: ">"),
            let close = html[start...].range(of: "</title", options: .caseInsensitive)
        else { return nil }
        let decoded = decodingEntities(String(html[html.index(after: start)..<close.lowerBound]))
        let words = decoded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return nil }
        return String(words.prefix(longest))
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "ndash": "–", "mdash": "—",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "hellip": "…", "middot": "·", "copy": "©",
        "reg": "®", "trade": "™", "eacute": "é", "egrave": "è", "aacute": "á", "agrave": "à", "uuml": "ü",
        "ouml": "ö", "auml": "ä", "ccedil": "ç", "ntilde": "ñ", "szlig": "ß",
    ]

    private static func decodingEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = text[...]
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semicolon = after.prefix(12).firstIndex(of: ";"), let character = entity(after[..<semicolon]) {
                result += character
                rest = after[after.index(after: semicolon)...]
            } else {
                result += "&"
                rest = after
            }
        }
        return result + rest
    }

    private static func entity(_ name: Substring) -> String? {
        if name.hasPrefix("#x") || name.hasPrefix("#X") {
            return UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
        }
        if name.hasPrefix("#") {
            return UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) }
        }
        return named[String(name)]
    }
}

extension Data {
    fileprivate func lowercased() -> Data {
        Data(map { (65...90).contains($0) ? $0 + 32 : $0 })
    }
}
