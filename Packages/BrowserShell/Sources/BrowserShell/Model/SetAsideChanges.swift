import BrowserCore
import Foundation
import Observation

/// The property changes of one Marfa that could not be saved after their control went: the person went to another
/// item, the panel was hidden or the item's window closed.
///
/// The app makes one for each open Marfa and gives it to every window, so a change set aside in a window that has
/// closed is still listed in the main window, with why, until it is kept or let go. Each stays registered with
/// ``UnsavedText`` until then, so a quit, a close or a sign-out tries it again and stops while it cannot be kept.
@MainActor
@Observable
public final class SetAsideChanges {
    /// A change that could not be saved, with why.
    struct Item: Identifiable {
        let id: UUID
        var draft: PropertyEditModel.Draft
        /// Why it was not kept, in words.
        var problem: String
    }

    /// The changes, oldest first.
    private(set) var items: [Item] = []
    @ObservationIgnored private let saving: PropertySaving
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private var registrations: [UUID: UnsavedText.Registration] = [:]
    @ObservationIgnored private var inFlight: [UUID: Task<PropertySaving.Attempt, Never>] = [:]

    /// The changes of the Marfa that `editing` writes to, registered with the app's `unsaved` list.
    public convenience init(editing: any ItemPropertyEditing, unsaved: UnsavedText) {
        self.init(editing: editing, unsaved: unsaved, calendar: .current, locale: .current)
    }

    init(editing: any ItemPropertyEditing, unsaved: UnsavedText, calendar: Calendar, locale: Locale) {
        saving = PropertySaving(editing: editing, calendar: calendar, locale: locale)
        self.unsaved = unsaved
    }

    /// Holds a change that could not be saved.
    ///
    /// - Parameter saving: The save of the change still under way, whose answer settles it. Try Again and a quit wait
    ///   for it rather than write the change a second time. Its control calls the change's `saved` when it is kept.
    func add(_ draft: PropertyEditModel.Draft, problem: String, saving: Task<PropertySaving.Attempt, Never>? = nil) {
        let id = UUID()
        items.append(Item(id: id, draft: draft, problem: problem))
        registrations[id] = unsaved.register(Words.propertyOfItem(draft.label, draft.itemName)) {
            await self.retry(id)
        }
        if let saving { follow(id, saving, savedByControl: true) }
    }

    /// Saves a change again, at the version it now knows.
    @discardableResult
    func retry(_ id: UUID) async -> FlushOutcome {
        if let running = inFlight[id] { return await running.value.outcome }
        guard let item = items.first(where: { $0.id == id }) else { return .nothingToSave }
        let attempt = Task { await self.saving.save(item.draft, clearing: false, how: .setAside) }
        return await follow(id, attempt, savedByControl: false).value.outcome
    }

    /// Takes in what became of a save of the change `id` once it answers.
    @discardableResult
    private func follow(_ id: UUID, _ saving: Task<PropertySaving.Attempt, Never>, savedByControl: Bool)
        -> Task<PropertySaving.Attempt, Never>
    {
        let task = Task { () -> PropertySaving.Attempt in
            let attempt = await saving.value
            inFlight[id] = nil
            switch attempt.outcome {
            case .kept, .nothingToSave:
                drop(id)
                if !savedByControl { await attempt.draft.saved() }
            case .failed:
                if let index = items.firstIndex(where: { $0.id == id }) {
                    items[index].draft = attempt.draft
                    items[index].problem = attempt.problem ?? ""
                }
            }
            return attempt
        }
        inFlight[id] = task
        return task
    }

    /// Lets a change go, as Escape does for an open control.
    func discard(_ id: UUID) {
        drop(id)
    }

    /// The value a change carries, as words to copy.
    func copyText(of id: UUID) -> String? {
        items.first { $0.id == id }.map { saving.copyText(of: $0.draft) }
    }

    private func drop(_ id: UUID) {
        items.removeAll { $0.id == id }
        if let registration = registrations.removeValue(forKey: id) { unsaved.unregister(registration) }
    }
}
