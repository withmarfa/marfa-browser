import BrowserCore
import Observation

/// Where a page's read of its Marfa stands.
enum OwnerLoad: Hashable, Sendable {
    /// Nothing has been asked yet.
    case notLoaded
    /// The first read is under way.
    case loading
    /// The page shows what the Marfa answered.
    case loaded
    /// The first read did not work. The page says why in the owner's words and offers to try again or to sign in again.
    case failed(OwnerFailure)

    var isLoading: Bool { self == .loading }
    var failure: OwnerFailure? {
        if case .failed(let failure) = self { failure } else { nil }
    }

    /// What a read that failed leaves the page showing: the failure, or, for a read canceled because its page went
    /// away, what it showed before the read, so the page reads again when it comes back.
    func after(_ failure: OwnerFailure) -> OwnerLoad {
        guard Task.isCancelled else { return .failed(failure) }
        return self == .loading ? .notLoaded : self
    }
}

/// What a page that holds text the owner typed keeps when a save does not work.
///
/// The text stays where the owner typed it and ``problem`` says why, so a refused save never loses it.
@MainActor
protocol OwnerDraftHolding: AnyObject {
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
        // Held strongly: the draft must outlive its page until it is saved or reported.
        unsaved?.register(name) {
            guard holder.hasUnsavedDraft else { return .nothingToSave }
            if let failure = await holder.saveDraft() { return .failed(reason: failure.message(keepingDraft: true)) }
            return .kept
        }
    }
}

/// A model's place in the app's list of text fields to save, which it takes once and gives back when its page goes.
@MainActor
struct DraftSlot {
    private var registration: UnsavedText.Registration?
    /// The place given back last, which stays on the list while its draft is neither saved nor read in its report.
    private var letGo: UnsavedText.Registration?
    /// Whether the holder registered holds a draft.
    private var hasDraft: @MainActor () -> Bool = { false }

    /// Registers `holder`.
    ///
    /// Registering again while registered does nothing, so the list never holds it twice. A place given back whose
    /// draft is still on the list gives way to this one, because the page that shows the draft lists it again.
    mutating func register(_ name: String, holder: some OwnerDraftHolding, in context: OwnerContext) {
        guard registration == nil else { return }
        if let letGo { context.unsaved?.unregister(letGo) }
        letGo = nil
        registration = context.register(name, holder: holder)
        hasDraft = { [weak holder] in holder?.hasUnsavedDraft ?? false }
    }

    /// Gives the place back as the page goes: a draft is saved, or it stays on the list and is reported.
    ///
    /// The report carries no text, because a draft may hold a secret, and the draft stays in its model. With no draft,
    /// the place is given back at once.
    @discardableResult
    mutating func unregister(from context: OwnerContext) -> Task<Void, Never>? {
        guard let registration, let unsaved = context.unsaved else { return nil }
        self.registration = nil
        guard hasDraft() else {
            unsaved.unregister(registration)
            return nil
        }
        letGo = registration
        return unsaved.letGo(registration)
    }
}
