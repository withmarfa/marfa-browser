import Foundation
import Marfa

/// Why a typed address cannot be opened.
public enum AddressProblem: Error, Hashable, CustomStringConvertible {
    /// Nothing was typed.
    case empty
    /// The text is not an `http` or `https` address with a host, or it holds a user or a password.
    case notAnAddress
    /// The address is plain `http` to a machine other than this one, so a sign-in sent to it could be read on the way.
    case plainHTTP(origin: String)

    public var description: String {
        switch self {
        case .empty: Words.addressEmpty.string
        case .notAnAddress: Words.addressNotAnAddress.string
        case .plainHTTP(let origin): Words.addressPlainHTTP(origin)
        }
    }
}

/// The address of a Marfa as a person types it.
public enum MarfaAddress {
    /// The address in `text`, with `https://` added when the scheme was left out.
    ///
    /// Plain `http` is accepted only for this machine (`localhost`, `127.0.0.0/8` and `::1`), by the rule
    /// ``Server/plainHTTPOrigin`` holds, which the command line also follows.
    public static func parse(_ text: String) throws(AddressProblem) -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme), ["http", "https"].contains(url.scheme?.lowercased()),
            let host = url.host(), !host.isEmpty, let server = try? Server(url: url, key: "")
        else { throw .notAnAddress }
        if let origin = server.plainHTTPOrigin { throw .plainHTTP(origin: origin) }
        return url
    }
}
