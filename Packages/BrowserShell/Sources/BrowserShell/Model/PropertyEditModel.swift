import BrowserCore
import Foundation
import Marfa
import Observation

/// The one property of an item that a window's panel is changing.
///
/// A window holds one, so a value outlives the page it was typed on. It holds what the person typed or chose until it
/// is saved, registered with ``UnsavedText``, so a quit, a closed window or a sign-out saves it first, whether or not
/// its page is still there. A change that is not kept stays in the control with why, or, once the person has gone to
/// another item or the page went, is handed to the Marfa's ``SetAsideChanges``, which every window of the Marfa shows.
@MainActor
@Observable
final class PropertyEditModel {
    /// A property being changed.
    struct Draft {
        /// This change, apart from any other change to the same property.
        var id = UUID()
        var itemID: String
        /// The item's type, for its icon where the change is listed apart from its item.
        var itemType: String?
        /// The item's name, to say which item a change set aside belongs to.
        var itemName: String
        var name: String
        var label: String
        var field: PropertyField
        /// What the control holds now.
        var entry: PropertyEntry
        /// What the control started with, or what the item holds after a conflict.
        var initial: PropertyEntry
        /// The value the item held when the control opened, or after a conflict the value it holds now.
        var opened: JSONValue?
        /// Whether the person changed the control or asked for its value, so a value an empty property's control
        /// only shows, such as today's date, is written.
        var isChosen = false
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
    /// The changes of the Marfa that could not be saved after their control went.
    let setAside: SetAsideChanges
    @ObservationIgnored private let saving: PropertySaving
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private var registration: UnsavedText.Registration?
    /// The save under way, with the draft it saves.
    @ObservationIgnored private var inFlight: (draft: UUID, task: Task<PropertySaving.Attempt, Never>)?

    init(
        editing: any ItemPropertyEditing, unsaved: UnsavedText, setAside: SetAsideChanges,
        calendar: Calendar = .current, locale: Locale = .current
    ) {
        saving = PropertySaving(editing: editing, calendar: calendar, locale: locale)
        self.unsaved = unsaved
        self.setAside = setAside
    }

    /// The change being made to the property `name` of `itemID`, or `nil` where it is not that one.
    func draft(of itemID: String, _ name: String) -> Draft? {
        guard let draft, draft.itemID == itemID, draft.name == name else { return nil }
        return draft
    }

    /// Opens the control for a property, after saving the one that is open.
    ///
    /// Where the open one is another property of the same item and cannot be kept, it stays open with its reason and
    /// nothing else opens. Where it is on another item, it is set aside with its reason and this one opens.
    func begin(
        itemID: String, itemType: String?, itemName: String, name: String, label: String, field: PropertyField,
        value: JSONValue?, version: Int64, words: @escaping @MainActor (JSONValue?) -> String?,
        saved: @escaping @MainActor () async -> Void
    ) async {
        if let open = draft, open.itemID != itemID {
            await leave()
        } else if let open = draft, open.name != name {
            if case .failed = await flush() { return }
        }
        guard draft == nil else { return }
        let entry = saving.entry(of: field, for: value)
        draft = Draft(
            itemID: itemID, itemType: itemType, itemName: itemName, name: name, label: label, field: field,
            entry: entry, initial: entry, opened: value, version: version, words: words, saved: saved)
        problem = nil
        // Held strongly: the value must outlive the page it was typed on until it is kept.
        registration = unsaved.register(Words.propertyOfItem(label, itemName)) { await self.flush() }
    }

    /// Takes what the person typed or chose into the control.
    func set(_ entry: PropertyEntry) {
        draft?.entry = entry
        draft?.isChosen = true
    }

    /// Puts the value back: nothing is written and nothing is kept.
    func cancel() {
        finish()
    }

    /// Saves what the control holds because the person asked: Return, a choice, a switch or Send Again.
    ///
    /// What an empty property's control shows is written too. A change that cannot be saved stays in the control.
    @discardableResult
    func commit() async -> FlushOutcome {
        draft?.isChosen = true
        return await run(clearing: false)
    }

    /// Saves what the control holds because the control is going: the field lost focus, or a quit, a close or
    /// another property asks.
    ///
    /// Nothing is written for a control the person left as it started.
    @discardableResult
    func flush() async -> FlushOutcome {
        await run(clearing: false)
    }

    /// Clears the property.
    @discardableResult
    func clear() async -> FlushOutcome {
        await run(clearing: true)
    }

    /// Saves what is open because its item is no longer shown, and sets it aside with why where it cannot be kept.
    ///
    /// It waits no longer than ``UnsavedText`` waits for a quit. A save still under way then is set aside as it
    /// stands, and settles the change set aside when it answers, so nothing is written twice.
    func leave() async {
        guard draft != nil else { return }
        let saving = Task { await self.flush() }
        guard let outcome = await unsaved.withinPatience(saving) else {
            if let left = draft {
                let attempt = inFlight?.draft == left.id ? inFlight?.task : nil
                setAside.add(left, problem: Words.didNotFinishInTime.string, saving: attempt)
            }
            finish()
            return
        }
        guard case .failed = outcome, let left = draft else { return }
        setAside.add(left, problem: problem ?? "")
        finish()
    }

    // MARK: Saving

    /// How the person sends a change again after it was not kept, which the words name.
    enum Resend {
        /// Return in a text or date field.
        case typed
        /// Send Again beside a pop-up or a switch.
        case chosen
        /// Try Again on a change set aside.
        case setAside
    }

    private func run(clearing: Bool) async -> FlushOutcome {
        guard let start = draft else { return .nothingToSave }
        if let inFlight, inFlight.draft == start.id { return await inFlight.task.value.outcome }
        let how: Resend = start.field.kind.isTyped || start.entry.hasTime != nil ? .typed : .chosen
        let task = Task { () -> PropertySaving.Attempt in
            var attempt = await self.saving.save(start, clearing: clearing, how: how)
            attempt.outcome = self.settle(attempt, from: start)
            return attempt
        }
        inFlight = (start.id, task)
        let outcome = await task.value.outcome
        if inFlight?.draft == start.id { inFlight = nil }
        if case .kept = outcome, draft?.id != start.id { await start.saved() }
        return outcome
    }

    /// Takes in what became of a save of the open control, keeping anything typed while it was under way.
    ///
    /// A save of a draft that is no longer open changes nothing that is open.
    private func settle(_ attempt: PropertySaving.Attempt, from start: Draft) -> FlushOutcome {
        guard var now = draft, now.id == start.id else { return attempt.outcome }
        let typedSince = now.entry != start.entry
        switch attempt.outcome {
        case .nothingToSave, .kept:
            guard typedSince else {
                finish()
                return attempt.outcome
            }
            // What was saved is now what the item holds; what was typed since stays open as a change of its own.
            now.initial = start.entry
            now.opened = attempt.written
            now.version = attempt.draft.version
            draft = now
            problem = nil
            return attempt.outcome
        case .failed:
            now.version = attempt.draft.version
            now.initial = attempt.draft.initial
            now.opened = attempt.draft.opened
            draft = now
            problem = attempt.problem
            return attempt.outcome
        }
    }

    private func finish() {
        draft = nil
        problem = nil
        if let registration { unsaved.unregister(registration) }
        registration = nil
    }
}

/// Writes a property change and says what became of it, for the open control and for a change set aside.
@MainActor
struct PropertySaving {
    let editing: any ItemPropertyEditing
    let calendar: Calendar
    let locale: Locale

    /// How many times a change is written again at a newer version that left the property as it was.
    static let rewrites = 3

    struct Attempt {
        var outcome: FlushOutcome
        var draft: PropertyEditModel.Draft
        var problem: String? = nil
        /// The value written, where it was kept.
        var written: JSONValue? = nil
    }

    /// What a control starts with for the value the item holds now.
    func entry(of field: PropertyField, for value: JSONValue?) -> PropertyEntry {
        field.kind.entry(for: value, calendar: calendar, locale: locale)
    }

    /// The value a change carries, as words to copy.
    func copyText(of draft: PropertyEditModel.Draft) -> String {
        switch draft.entry {
        case .text(let text): return text
        case .flag, .date, .day:
            let value = try? draft.field.kind.value(for: draft.entry, calendar: calendar, locale: locale)
            return value.flatMap { draft.words($0) ?? $0.string ?? $0.description } ?? ""
        }
    }

    /// Writes a draft's value at the version it was read at.
    ///
    /// Where the item moved on but the property did not, it writes again at the newer version. Where the property
    /// moved too, nothing is written, and the draft takes the value the item holds now as where it starts, so the
    /// person sees it and choosing their value again writes it.
    func save(_ start: PropertyEditModel.Draft, clearing: Bool, how: PropertyEditModel.Resend) async -> Attempt {
        var draft = start
        let value: JSONValue?
        if clearing {
            value = nil
        } else {
            do {
                value = try draft.field.kind.value(for: draft.entry, calendar: calendar, locale: locale)
            } catch {
                let reason = Words.entryProblem(error)
                return Attempt(outcome: .failed(reason: reason), draft: draft, problem: reason)
            }
            if Self.isUnchanged(draft, value: value) { return Attempt(outcome: .nothingToSave, draft: draft) }
        }
        if value == nil, draft.field.required {
            let reason = Words.requiredProperty(draft.label)
            return Attempt(outcome: .failed(reason: reason), draft: draft, problem: reason)
        }
        for _ in 0...Self.rewrites {
            switch await editing.setProperty(draft.name, to: value, of: draft.itemID, readAt: draft.version) {
            case .saved:
                return Attempt(outcome: .kept, draft: draft, written: value)
            case .newer(let now, let version):
                draft.version = version
                if now == draft.opened { continue }
                draft.opened = now
                draft.initial = entry(of: draft.field, for: now)
                let reason = Words.changedElsewhere(draft.words(now), how: how)
                return Attempt(outcome: .failed(reason: reason), draft: draft, problem: reason)
            case .refused(let reason):
                return Attempt(outcome: .failed(reason: reason), draft: draft, problem: Words.notAccepted(reason))
            }
        }
        let reason = Words.keptChanging(how: how)
        return Attempt(outcome: .failed(reason: reason), draft: draft, problem: reason)
    }

    /// Whether writing `value` would change nothing the property holds.
    ///
    /// A property that held a value is unchanged while its control holds what it started with. An empty one is
    /// unchanged while its control would clear it, or while it holds only what the control shows by itself.
    private static func isUnchanged(_ draft: PropertyEditModel.Draft, value: JSONValue?) -> Bool {
        guard draft.opened != nil else { return value == nil || !draft.isChosen }
        return draft.entry == draft.initial
    }
}
