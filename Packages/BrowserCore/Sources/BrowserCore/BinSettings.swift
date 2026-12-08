/// Reads how long the Marfa keeps what is in its Bin.
///
/// The Marfa holds this as its `trash_retention_days` setting, which only the Marfa can answer.
@MainActor
public protocol BinSettings: AnyObject, Sendable {
    /// How many days an item stays in the Bin before the Marfa deletes it for good, 0 when nothing in the Bin expires,
    /// or `nil` when the setting cannot be read, such as offline or with a key that may not read the settings.
    func binRetentionDays() async -> Int?
}
