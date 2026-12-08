import BrowserCore
import Foundation
import Observation

/// The items the open Marfa keeps as recently opened on this Mac, which the Search pane counts and clears.
@MainActor
@Observable
public final class RecentlyOpenedModel {
    /// How many items the open Marfa keeps, or `nil` while no Marfa is open.
    public private(set) var count: Int?

    @ObservationIgnored private let instanceID: @MainActor () -> String?
    @ObservationIgnored private let defaults: UserDefaults

    /// - Parameter instanceID: The instance ID of the Marfa open now, or `nil` while none is.
    public init(instanceID: @escaping @MainActor () -> String?, defaults: UserDefaults = .standard) {
        self.instanceID = instanceID
        self.defaults = defaults
    }

    /// Whether Clear has anything to forget.
    public var canClear: Bool { (count ?? 0) > 0 }

    /// Reads the count again.
    public func refresh() {
        let count = store?.count
        if count != self.count { self.count = count }
    }

    /// Forgets every item the open Marfa kept, on this Mac only.
    public func clear() {
        store?.clear()
        refresh()
    }

    private var store: RecentItems? {
        instanceID().map { RecentItems(instanceID: $0, defaults: defaults) }
    }
}
