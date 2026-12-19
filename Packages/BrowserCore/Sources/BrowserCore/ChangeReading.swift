import Foundation
import Observation

/// The words of a change the Marfa did not take, as the person typed them.
///
/// The strings are the ones the copy holds, byte for byte.
public struct KeptText: Hashable, Sendable {
    /// A property the change set, other than the title and the text.
    public struct Property: Hashable, Sendable {
        /// The property's label, or its name where the type gives none.
        public var name: String
        /// The value the change carried: a string as it was typed, any other value as JSON writes it.
        public var value: String

        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }

    public var title: String?
    public var body: String?
    public var properties: [Property]

    public init(title: String? = nil, body: String? = nil, properties: [Property] = []) {
        self.title = title
        self.body = body
        self.properties = properties
    }

    /// What Copy Text puts on the pasteboard: the title, the text and then each property as its name and value on a
    /// line, with a blank line between the parts there are.
    public var combined: String? {
        var parts = [title, body].compactMap(\.self)
        if !properties.isEmpty {
            parts.append(properties.map { "\($0.name): \($0.value)" }.joined(separator: "\n"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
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
    /// The item's name, or the title the change carried where the copy does not hold the item, or `nil` where there is
    /// none.
    public var itemTitle: String?
    /// The item's type, for its icon: the copy's, or the one a create names, or `nil` where neither is known.
    public var itemType: String?
    /// What changed, in a word such as Text, New or Tag, or the names of the properties a change sets.
    public var what: String
    public var standing: Standing
    /// Why the change is not going, or `nil` for a change that is only waiting.
    public var reason: String?
    /// Whether the copy lets the change go again, which the app asks of it with ``ChangeReading/sendAgain(_:)``.
    public var canSendAgain: Bool
    /// Whether the item is in the copy, so opening it shows something that is true of the change.
    ///
    /// Opening a refused edit shows the Marfa's version of the item, not the person's words: those are in ``text``.
    public var canOpen: Bool
    /// The text a refused change carried, kept so the person can get it back.
    public var text: KeptText?
    /// When the app queued the change, or `nil` where that is not known.
    public var queuedAt: Date?

    public init(
        id: String, itemID: String?, itemTitle: String?, itemType: String? = nil, what: String, standing: Standing,
        reason: String?, canSendAgain: Bool = false, canOpen: Bool = false, text: KeptText? = nil,
        queuedAt: Date? = nil
    ) {
        self.id = id
        self.itemID = itemID
        self.itemTitle = itemTitle
        self.itemType = itemType
        self.what = what
        self.standing = standing
        self.reason = reason
        self.canSendAgain = canSendAgain
        self.canOpen = canOpen
        self.text = text
        self.queuedAt = queuedAt
    }
}

/// How many changes the Marfa has not answered and how many it did not take, as the package counts them.
///
/// `unsent` maps to `SyncCounts.unsent` in marfa-swift's `CopyDriver`: the writes the driver sends by itself, those
/// held behind such a write included. It is not `SyncCounts.waiting`, which counts the held ones, whichever count they
/// fall in. `refused` maps to `SyncCounts.stuck`: the writes not sent until the app or the person acts, which are
/// refused, dead and blocked writes and those held behind them.
///
/// The counts only say whether anything is held and when to read it again. The changes the bar and the popover describe
/// are the ones ``ChangeReading/heldChanges()`` lists.
public struct ChangeCounts: Hashable, Sendable {
    public var unsent: Int
    public var refused: Int

    public init(unsent: Int = 0, refused: Int = 0) {
        self.unsent = unsent
        self.refused = refused
    }

    public static let none = ChangeCounts()

    public var isNone: Bool { unsent == 0 && refused == 0 }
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
    /// How many changes have no answer and how many the Marfa did not take.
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
    ///
    /// - Returns: The words to tell the person when the copy refused because it is closing or signing out, and `nil`
    ///   otherwise.
    @discardableResult
    func sendAgain(_ id: String) async -> String?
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
    @discardableResult
    public func sendAgain(_ id: String) async -> String? { nil }
}
