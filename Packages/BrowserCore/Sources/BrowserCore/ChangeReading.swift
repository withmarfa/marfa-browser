import Foundation
import Observation

/// The words of a change the Marfa did not take, as the person typed them.
///
/// The strings are the ones the copy holds, byte for byte.
public struct KeptText: Hashable, Sendable {
    public var title: String?
    public var body: String?

    public init(title: String? = nil, body: String? = nil) {
        self.title = title
        self.body = body
    }

    /// What Copy Text puts on the pasteboard: the title, a blank line and the text, with whichever of them there is.
    public var combined: String? {
        switch (title, body) {
        case (let title?, let body?): "\(title)\n\n\(body)"
        case (let title?, nil): title
        case (nil, let body?): body
        case (nil, nil): nil
        }
    }
}

/// A change the Marfa has not taken, as the status popover shows it.
public struct HeldChange: Hashable, Sendable, Identifiable {
    /// Where the change stands.
    public enum Standing: Hashable, Sendable {
        /// It will go with a later send: the next one, or the first after the person signs in again.
        case waiting
        /// It will not go as it is: the Marfa refused it, the sign-in does not allow it, or it cannot go without a
        /// change that will not go.
        case refused
    }

    public var id: String
    /// The item the change is to, or `nil` where it is to none, such as an upload.
    public var itemID: String?
    /// The item's name, or `nil` where it has none or the copy does not hold it.
    public var itemTitle: String?
    /// The item's type, for its icon, or `nil` where the copy does not hold the item.
    public var itemType: String?
    /// What changed, in a word such as Text, New or Tag.
    public var what: String
    public var standing: Standing
    /// Why the change is not going, or `nil` for a change that is only waiting.
    public var reason: String?
    /// Whether the copy lets the change go again, which the app asks of it with ``ChangeReading/sendAgain(_:)``.
    public var canSendAgain: Bool
    /// The text a refused change carried, kept so the person can get it back.
    public var text: KeptText?

    public init(
        id: String, itemID: String?, itemTitle: String?, itemType: String? = nil, what: String, standing: Standing,
        reason: String?, canSendAgain: Bool = false, text: KeptText? = nil
    ) {
        self.id = id
        self.itemID = itemID
        self.itemTitle = itemTitle
        self.itemType = itemType
        self.what = what
        self.standing = standing
        self.reason = reason
        self.canSendAgain = canSendAgain
        self.text = text
    }
}

/// How many changes wait and how many the Marfa did not take.
public struct ChangeCounts: Hashable, Sendable {
    public var waiting: Int
    public var refused: Int

    public init(waiting: Int = 0, refused: Int = 0) {
        self.waiting = waiting
        self.refused = refused
    }

    public static let none = ChangeCounts()

    public var isNone: Bool { waiting == 0 && refused == 0 }
}

/// How far the first fill of the copy has come.
public struct CatchUp: Hashable, Sendable {
    /// The items listed so far.
    public var have: Int
    /// The items the Marfa said it holds, or `nil` where it did not count them.
    public var expected: Int?

    public init(have: Int, expected: Int?) {
        self.have = have
        self.expected = expected
    }

    /// The share that is here, from 0 to 1, or `nil` without a count to measure against.
    public var share: Double? {
        guard let expected else { return nil }
        guard expected > 0 else { return 1 }
        return min(Double(have) / Double(expected), 1)
    }
}

/// What the status popover reads of the copy's sync.
///
/// That is the first fill, when the copy last caught up, and the changes the Marfa has not taken. It changes nothing
/// but through ``sendAgain(_:)``.
///
/// The properties are observable, so the bar's button follows them.
@MainActor
public protocol ChangeReading: AnyObject, Observable {
    /// How many changes wait and how many the Marfa did not take.
    var counts: ChangeCounts { get }
    /// How far the first fill has come, while one runs.
    var catchUp: CatchUp? { get }
    /// When the copy last finished a pull from its Marfa, or `nil` when it never has.
    var lastCaughtUp: Date? { get }

    /// Every change the copy holds that the Marfa has not taken, waiting ones and refused ones, in the order queued.
    func heldChanges() async throws -> [HeldChange]

    /// Lets the change `id` go again and sends once, through the same path as every other write.
    ///
    /// It does nothing for a change whose ``HeldChange/canSendAgain`` is `false`.
    func sendAgain(_ id: String) async
}

/// A Marfa with nothing to send: no change waits, none was refused and no fill runs.
@MainActor
@Observable
public final class NoChanges: ChangeReading {
    public init() {}

    public var counts: ChangeCounts { .none }
    public var catchUp: CatchUp? { nil }
    public var lastCaughtUp: Date? { nil }

    public func heldChanges() async throws -> [HeldChange] { [] }
    public func sendAgain(_ id: String) async {}
}
