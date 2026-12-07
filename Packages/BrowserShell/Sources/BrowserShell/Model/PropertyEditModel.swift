import BrowserCore
import Foundation
import Marfa
import Observation

/// The one property of an item that the panel is changing, and the changes that could not be saved after their
/// control went.
///
/// A window holds one, so a value outlives the page it was typed on. It holds what the person typed or chose until it
/// is saved, and each value is registered with ``UnsavedText`` until it is kept, so a quit, a closed window or a
/// sign-out saves it first, whether or not its page is still there. A change that is not kept stays in the control
/// with why, or, once the person has gone to another item, is set aside with why, where they can save it again, copy
/// it or let it go.
@MainActor
@Observable
final class PropertyEditModel {
    /// A property being changed.
    struct Draft {
        var itemID: String
        /// The item's name, to say which item a change set aside belongs to.
        var itemName: String
        var name: String
        var label: String
        var field: PropertyField
        /// What the control holds now.
        var entry: PropertyEntry
        /// What the control started with, or what the item holds after a conflict, so leaving it so writes nothing.
        var initial: PropertyEntry
        /// The value the item held when the control opened, or after a conflict the value it holds now.
        var opened: JSONValue?
        /// The version of the item the person read the property at.
        var version: Int64
        /// The words for a value of the property, to say what it changed to elsewhere.
        var words: @MainActor (JSONValue?) -> String?
        /// Runs after the change is saved.
        var saved: @MainActor () async -> Void
    }

    /// A change that could not be saved after the person went to another item or the page went.
    struct SetAside: Identifiable {
        let id: UUID
        var draft: Draft
        /// Why it was not kept, in words.
        var problem: String
    }

    private(set) var draft: Draft?
    /// Why the change was not kept, in words, under the control.
    private(set) var problem: String?
    /// The changes that could not be saved after their control went, oldest first.
    private(set) var setAside: [SetAside] = []
    @ObservationIgnored private let editing: any ItemPropertyEditing
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private var registration: UnsavedText.Registration?
    @ObservationIgnored private var asideRegistrations: [UUID: UnsavedText.Registration] = [:]
    @ObservationIgnored private var inFlight: Task<FlushOutcome, Never>?
    @ObservationIgnored private var asideInFlight: [UUID: Task<Attempt, Never>] = [:]

    /// How many times a change is written again at a newer version that left the property as it was.
    private static let rewrites = 3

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
    /// Where the open one is another property of the same item and cannot be kept, it stays open with its reason and
    /// nothing else opens. Where it is on another item, it is set aside with its reason and this one opens.
    func begin(
        itemID: String, itemName: String, name: String, label: String, field: PropertyField, value: JSONValue?,
        version: Int64, words: @escaping @MainActor (JSONValue?) -> String?,
        saved: @escaping @MainActor () async -> Void
    ) async {
        if let open = draft, open.itemID != itemID {
            await leave()
        } else if let open = draft, open.name != name {
            if case .failed = await commit() { return }
        }
        guard draft == nil else { return }
        let entry = field.kind.entry(for: value, calendar: calendar, locale: locale)
        draft = Draft(
            itemID: itemID, itemName: itemName, name: name, label: label, field: field, entry: entry, initial: entry,
            opened: value, version: version, words: words, saved: saved)
        problem = nil
        // Held strongly: the value must outlive the page it was typed on until it is kept.
        registration = unsaved.register(Words.propertyOfItem(label, itemName)) { await self.commit() }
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
        await run(clearing: false)
    }

    /// Clears the property.
    @discardableResult
    func clear() async -> FlushOutcome {
        await run(clearing: true)
    }

    /// Saves what is open because its item is no longer shown, and sets it aside with why where it cannot be kept.
    func leave() async {
        guard draft != nil else { return }
        guard case .failed = await commit(), let left = draft else { return }
        let id = UUID()
        setAside.append(SetAside(id: id, draft: left, problem: problem ?? ""))
        asideRegistrations[id] = unsaved.register(Words.propertyOfItem(left.label, left.itemName)) {
            await self.retry(id)
        }
        finish()
    }

    /// Saves a change that was set aside again, at the version it now knows.
    @discardableResult
    func retry(_ id: UUID) async -> FlushOutcome {
        if let running = asideInFlight[id] { return await running.value.outcome }
        guard let aside = setAside.first(where: { $0.id == id }) else { return .nothingToSave }
        let task = Task { await self.save(aside.draft, clearing: false, how: .setAside) }
        asideInFlight[id] = task
        let attempt = await task.value
        asideInFlight[id] = nil
        switch attempt.outcome {
        case .kept, .nothingToSave:
            drop(id)
            await attempt.draft.saved()
        case .failed:
            if let index = setAside.firstIndex(where: { $0.id == id }) {
                setAside[index].draft = attempt.draft
                setAside[index].problem = attempt.problem ?? ""
            }
        }
        return attempt.outcome
    }

    /// Lets a change that was set aside go, as Escape does for an open control.
    func discard(_ id: UUID) {
        drop(id)
    }

    /// The value a change carries, as words to copy.
    func copyText(of draft: Draft) -> String {
        switch draft.entry {
        case .text(let text): return text
        case .flag, .date, .day:
            let value = try? draft.field.kind.value(for: draft.entry, calendar: calendar, locale: locale)
            return value.flatMap { draft.words($0) ?? $0.string ?? $0.description } ?? ""
        }
    }

    // MARK: Saving

    /// How the person sends a change again after a conflict, which the words name.
    enum Resend {
        /// Return in a text or date field.
        case typed
        /// Send Again beside a pop-up or a switch.
        case chosen
        /// Save Again on a change set aside.
        case setAside
    }

    private struct Attempt {
        var outcome: FlushOutcome
        var draft: Draft
        var problem: String? = nil
        /// The value written, where it was kept.
        var written: JSONValue? = nil
    }

    private func run(clearing: Bool) async -> FlushOutcome {
        if let inFlight { return await inFlight.value }
        guard let start = draft else { return .nothingToSave }
        let how: Resend = start.field.kind.isTyped || start.entry.hasTime != nil ? .typed : .chosen
        let task = Task { () -> FlushOutcome in
            let attempt = await self.save(start, clearing: clearing, how: how)
            return self.settle(attempt, from: start)
        }
        inFlight = task
        let outcome = await task.value
        inFlight = nil
        if case .kept = outcome, draft == nil { await start.saved() }
        return outcome
    }

    /// Takes in what became of a save of the open control, keeping anything typed while it was under way.
    private func settle(_ attempt: Attempt, from start: Draft) -> FlushOutcome {
        guard var now = draft else { return attempt.outcome }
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

    /// Writes a draft's value at the version it was read at.
    ///
    /// Where the item moved on but the property did not, it writes again at the newer version. Where the property
    /// moved too, nothing is written, and the draft takes the value the item holds now as where it starts, so the
    /// person sees it and choosing their value again writes it.
    private func save(_ start: Draft, clearing: Bool, how: Resend) async -> Attempt {
        var draft = start
        if !clearing, draft.entry == draft.initial { return Attempt(outcome: .nothingToSave, draft: draft) }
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
                draft.initial = draft.field.kind.entry(for: now, calendar: calendar, locale: locale)
                let reason = Words.changedElsewhere(draft.words(now), how: how)
                return Attempt(outcome: .failed(reason: reason), draft: draft, problem: reason)
            case .refused(let reason):
                return Attempt(outcome: .failed(reason: reason), draft: draft, problem: Words.notAccepted(reason))
            }
        }
        let reason = Words.changedElsewhere(draft.words(draft.opened), how: how)
        return Attempt(outcome: .failed(reason: reason), draft: draft, problem: reason)
    }

    private func finish() {
        draft = nil
        problem = nil
        if let registration { unsaved.unregister(registration) }
        registration = nil
    }

    private func drop(_ id: UUID) {
        setAside.removeAll { $0.id == id }
        if let registration = asideRegistrations.removeValue(forKey: id) { unsaved.unregister(registration) }
    }
}
