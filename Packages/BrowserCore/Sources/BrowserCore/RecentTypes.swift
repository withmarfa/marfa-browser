import Foundation

/// The types a person made items of most recently in one Marfa, newest first, for the New menu and Quick Add.
///
/// Each Marfa keeps its own list on this Mac, by instance ID.
@MainActor
public struct RecentTypes {
    /// The most types the list keeps.
    public static let kept = 8

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults, instanceID: String) {
        self.defaults = defaults
        key = "recentTypes.\(instanceID)"
    }

    /// The types, newest first.
    public var types: [String] { defaults.stringArray(forKey: key) ?? [] }

    /// An item of `type` was made.
    public func made(_ type: String) {
        let list = [type] + types.filter { $0 != type }
        defaults.set(Array(list.prefix(Self.kept)), forKey: key)
    }
}
