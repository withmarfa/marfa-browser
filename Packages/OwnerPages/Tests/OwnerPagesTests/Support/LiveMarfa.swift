import Foundation

/// A test Marfa named by the environment, with a key that holds every owner permission.
struct LiveMarfa {
    let url: URL
    let key: String
    /// Whether the environment allows the live tests to write and delete: it repeats the Marfa's address.
    let allowsWrites: Bool

    init?() {
        let environment = ProcessInfo.processInfo.environment
        guard let address = environment["MARFA_API_URL"], let url = URL(string: address),
            let key = environment["MARFA_API_KEY"], !key.isEmpty
        else { return nil }
        self.url = url
        self.key = key
        allowsWrites = environment["MARFA_LIVE_DELETES"] == address
    }

    static var isConfigured: Bool { LiveMarfa() != nil }
    static var allowsWrites: Bool { LiveMarfa()?.allowsWrites ?? false }
}
