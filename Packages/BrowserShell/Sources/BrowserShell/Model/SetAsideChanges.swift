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
    func add(_ draft: PropertyEditModel.Draft, problem: String) {
        let id = UUID()
        items.append(Item(id: id, draft: draft, problem: problem))
        registrations[id] = unsaved.register(Words.propertyOfItem(draft.label, draft.itemName)) {
            await self.retry(id)
        }
    }

    /// Saves a change again, at the version it now knows.
    @discardableResult
    func retry(_ id: UUID) async -> FlushOutcome {
        if let running = inFlight[id] { return await running.value.outcome }
        guard let item = items.first(where: { $0.id == id }) else { return .nothingToSave }
        let task = Task { await self.saving.save(item.draft, clearing: false, how: .setAside) }
        inFlight[id] = task
        let attempt = await task.value
        inFlight[id] = nil
        switch attempt.outcome {
        case .kept, .nothingToSave:
            drop(id)
            await attempt.draft.saved()
        case .failed:
            if let index = items.firstIndex(where: { $0.id == id }) {
                items[index].draft = attempt.draft
                items[index].problem = attempt.problem ?? ""
            }
        }
        return attempt.outcome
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
