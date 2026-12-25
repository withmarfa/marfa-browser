import Foundation

/// Reads how long the Marfa keeps what is in its Bin, which only the Marfa can answer.
@MainActor
public protocol BinSettings: AnyObject, Sendable {
    /// How many days an item stays in the Bin before the Marfa deletes it for good, 0 when nothing in the Bin expires,
    /// or `nil` when the setting cannot be read, such as offline or with a key that may not read the settings.
    ///
    /// The Marfa holds this as its `trash_retention_days` setting.
    func binRetentionDays() async -> Int?

    /// The date from which the Marfa may delete each of `itemIDs` for good, by the item's ID.
    ///
    /// It can be later than the item's deleted date plus ``binRetentionDays()``, as for an item that came back to the
    /// Bin from a backup. An item with no date is left out: one the Bin does not hold, and every item while nothing in
    /// the Bin expires.
    ///
    /// It throws when the Marfa gives no answer, such as offline, with a sign-in that may not delete for good, or from
    /// a Marfa too old to be asked.
    func binDeletionDates(of itemIDs: [String]) async throws -> [String: Date]
}
