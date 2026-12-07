import BrowserCore
import Foundation
import Marfa
import Observation

/// The one property of an item that the panel is changing.
///
/// It holds what the person typed or chose until it is saved, and is registered with ``UnsavedText`` for as long as it
/// holds it, so a quit or a closed window saves it first. A change that is not kept stays in the control, with why.
@MainActor
@Observable
final class PropertyEditModel {
    /// A property being changed.
    struct Draft {
        var itemID: String
        var name: String
        var label: String
        var field: PropertyField
        /// What the control holds now.
        var entry: PropertyEntry
        /// What the control started with, so closing it untouched writes nothing.
        var initial: PropertyEntry
        /// The version of the item the person read the property at.
        var version: Int64
        /// The words for a value of the property, to say what it changed to elsewhere.
        var words: @MainActor (JSONValue?) -> String?
        /// Runs after the change is saved.
        var saved: @MainActor () async -> Void
    }

    private(set) var draft: Draft?
    /// Why the change was not kept, in words, under the control.
    private(set) var problem: String?
    @ObservationIgnored private let editing: any ItemPropertyEditing
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private var registration: UnsavedText.Registration?
    @ObservationIgnored private var inFlight: Task<FlushOutcome, Never>?

    init(
        editing: any ItemPropertyEditing, unsaved: UnsavedText, calendar: Calendar = .current,
        locale: Locale = .current
    ) {
        self.editing = editing
        self.unsaved = unsaved
        self.calendar = calendar
        self.locale = locale
    }

    /// The change being made to the property `name` of `itemID`, or `nil` where it is not that one.
    func draft(of itemID: String, _ name: String) -> Draft? {
        guard let draft, draft.itemID == itemID, draft.name == name else { return nil }
        return draft
    }

    /// Opens the control for a property, after saving the one that is open.
    ///
    /// Where the open one cannot be kept, it stays open with its reason and nothing else opens.
    func begin(
        itemID: String, name: String, label: String, field: PropertyField, value: JSONValue?, version: Int64,
        words: @escaping @MainActor (JSONValue?) -> String?, saved: @escaping @MainActor () async -> Void
    ) async {
        if let open = draft, open.itemID != itemID || open.name != name {
            if case .failed = await commit() { return }
        }
        guard draft == nil else { return }
        let entry = field.kind.entry(for: value, calendar: calendar, locale: locale)
        draft = Draft(
            itemID: itemID, name: name, label: label, field: field, entry: entry, initial: entry, version: version,
            words: words, saved: saved)
        problem = nil
        registration = unsaved.register(label) { [weak self] in await self?.commit() ?? .nothingToSave }
    }

    func set(_ entry: PropertyEntry) {
        draft?.entry = entry
    }

    /// Puts the value back: nothing is written and nothing is kept.
    func cancel() {
        finish()
    }

    /// Saves what the control holds.
    ///
    /// Nothing is written for a control left as it started. A change that cannot be saved stays in the control.
    @discardableResult
    func commit() async -> FlushOutcome {
        if let inFlight { return await inFlight.value }
        let task = Task { await self.write(clearing: false) }
        inFlight = task
        let outcome = await task.value
        inFlight = nil
        return outcome
    }

    /// Clears the property.
    @discardableResult
    func clear() async -> FlushOutcome {
        if let inFlight { return await inFlight.value }
        let task = Task { await self.write(clearing: true) }
        inFlight = task
        let outcome = await task.value
        inFlight = nil
        return outcome
    }

    private func write(clearing: Bool) async -> FlushOutcome {
        guard let draft else { return .nothingToSave }
        if !clearing, draft.entry == draft.initial {
            finish()
            return .nothingToSave
        }
        let value: JSONValue?
        if clearing {
            value = nil
        } else {
            do {
                value = try draft.field.kind.value(for: draft.entry, calendar: calendar, locale: locale)
            } catch {
                let reason = Words.entryProblem(error)
                problem = reason
                return .failed(reason: reason)
            }
        }
        if value == nil, draft.field.required {
            let reason = Words.requiredProperty(draft.label)
            problem = reason
            return .failed(reason: reason)
        }
        let answer = await editing.setProperty(draft.name, to: value, of: draft.itemID, readAt: draft.version)
        switch answer {
        case .saved:
            let saved = draft.saved
            finish()
            await saved()
            return .kept
        case .newer(let now, let version):
            self.draft?.version = version
            let reason = Words.changedElsewhere(draft.words(now))
            problem = reason
            return .failed(reason: reason)
        case .refused(let reason):
            problem = Words.notAccepted(reason)
            return .failed(reason: reason)
        }
    }

    private func finish() {
        draft = nil
        problem = nil
        if let registration { unsaved.unregister(registration) }
        registration = nil
    }
}
