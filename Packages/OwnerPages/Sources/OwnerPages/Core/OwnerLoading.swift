import BrowserCore
import Observation

/// Where a page's read of its Marfa stands.
public enum OwnerLoad: Hashable, Sendable {
    /// Nothing has been asked yet.
    case notLoaded
    /// The first read is under way.
    case loading
    /// The page shows what the Marfa answered.
    case loaded
    /// The first read did not work. The page says why in the owner's words and offers to try again or to sign in again.
    case failed(OwnerFailure)

    public var isLoading: Bool { self == .loading }
    public var failure: OwnerFailure? {
        if case .failed(let failure) = self { failure } else { nil }
    }
}

/// What a page that holds text the owner typed keeps when a save does not work.
///
/// The text stays where the owner typed it and ``problem`` says why, so a refused save never loses it.
@MainActor
public protocol OwnerDraftHolding: AnyObject {
    /// Whether the page holds text that has not been saved.
    var hasUnsavedDraft: Bool { get }
    /// Tries to save what the owner typed. It answers why it could not, or `nil` when it is saved.
    func saveDraft() async -> OwnerFailure?
}

extension OwnerContext {
    /// Registers `holder` with the app's list of text fields to save before it quits, and returns the place to give back
    /// when the page goes.
    ///
    /// It does nothing when the app lends no list.
    func register(_ name: String, holder: some OwnerDraftHolding) -> UnsavedText.Registration? {
        unsaved?.register(name) { [weak holder] in
            guard let holder, holder.hasUnsavedDraft else { return .nothingToSave }
            if let failure = await holder.saveDraft() { return .failed(reason: failure.message(keepingDraft: true)) }
            return .kept
        }
    }
}

/// A model's place in the app's list of text fields to save, which it takes once and gives back when its page goes.
@MainActor
struct DraftSlot {
    private var registration: UnsavedText.Registration?

    /// Registers `holder`.
    ///
    /// Registering again while registered does nothing, so the list never holds it twice.
    mutating func register(_ name: String, holder: some OwnerDraftHolding, in context: OwnerContext) {
        guard registration == nil else { return }
        registration = context.register(name, holder: holder)
    }

    mutating func unregister(from context: OwnerContext) {
        if let registration { context.unsaved?.unregister(registration) }
        registration = nil
    }
}
