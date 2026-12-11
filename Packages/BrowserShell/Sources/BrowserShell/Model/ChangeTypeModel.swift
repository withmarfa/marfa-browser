import BrowserCore
import Foundation

/// The item a Change Type sheet is open for.
struct ChangeTypeTarget: Identifiable, Hashable {
    let itemID: String
    var id: String { itemID }
}

/// The Change Type sheet's choices, from the moment it opens to the moment it saves or is cancelled.
///
/// The sheet opens on the item's own type, and the change can be made once another is chosen. The typed values are a
/// Marfa write that has not been made, so the sheet registers with ``UnsavedText`` while it is open, as the name sheets
/// do, and a quit waits for a change under way. A change Marfa refuses leaves the sheet open with what was typed and the
/// reason. Cancel keeps nothing, and so does a dismissal the person chooses, such as Escape. A sheet the app takes away,
/// such as with its window, makes the change as it goes, and what it cannot keep is reported with what was typed.
@MainActor
@Observable
final class ChangeTypeModel: SheetText {
    /// The types the item can be changed to.
    let types: [TypeEntry]
    /// The identifier of the item's own type, or `nil` until it is read.
    private(set) var current: String?
    /// The identifier of the type chosen.
    var selected: String {
        didSet { if selected != oldValue { loadFields() } }
    }
    /// What the type chosen requires that the item lacks.
    private(set) var needed: [RequiredField] = []
    /// The text typed for each required field, by the field's name.
    var values: [String: String] = [:]
    private(set) var failure: String?
    private(set) var isSaving = false
    private(set) var isReading = false

    /// Every type the Marfa knows, which names the item's own type where the item cannot be changed back to it.
    @ObservationIgnored private let every: [TypeEntry]
    @ObservationIgnored private let readCurrent: @MainActor () async throws -> String
    @ObservationIgnored private let read: @MainActor (String) async throws -> [RequiredField]
    /// Changes the type with the values, and gives the reason when it could not.
    @ObservationIgnored private let save: @MainActor (String, [String: String]) async -> String?
    @ObservationIgnored private let close: @MainActor () -> Void
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private var registration: UnsavedText.Registration?
    /// Whether the sheet's view is shown, so a change that lands after it went closes no other sheet.
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// The change under way, which a quit waits for.
    @ObservationIgnored private var saving: Task<String?, Never>?

    init(
        types: [TypeEntry], every: [TypeEntry] = [], unsaved: UnsavedText,
        current: @escaping @MainActor () async throws -> String,
        read: @escaping @MainActor (String) async throws -> [RequiredField],
        save: @escaping @MainActor (String, [String: String]) async -> String?, close: @escaping @MainActor () -> Void
    ) {
        self.types = types
        self.every = every
        self.unsaved = unsaved
        readCurrent = current
        self.read = read
        self.save = save
        self.close = close
        selected = ""
    }

    /// The types in the pop-up: the item's own first where it is not one of ``types``, so the pop-up can show it.
    var choices: [TypeEntry] {
        guard let current, !types.contains(where: { $0.id == current }) else { return types }
        let own = every.first { $0.id == current } ?? TypeEntry(id: current, label: current, plural: current)
        return [own] + types
    }

    /// The fields to type: the required ones a line can hold.
    var fields: [RequiredField] { needed.filter(\.isText) }

    /// Whether any value is typed.
    var hasText: Bool { values.values.contains { !Self.cleaned($0).isEmpty } }

    /// The first field to type that is still empty.
    private var missing: RequiredField? { fields.first { Self.cleaned(values[$0.name] ?? "").isEmpty } }

    /// Whether the main button is available: a type other than the item's own is chosen, and every line is filled.
    ///
    /// A required field that is not text does not hold it back: asking Marfa gives its reason, which the sheet shows.
    var canSubmit: Bool {
        current != nil && !selected.isEmpty && selected != current && !isSaving && !isReading && missing == nil
    }

    /// What to say under the fields: why the last change failed.
    var message: String? { failure }

    /// Reads the item's own type and chooses it, and puts the sheet on the list of text that writes Marfa data.
    func appear() {
        isShown = true
        if registration == nil {
            // Held strongly: what was typed must outlive the sheet until it is kept or reported.
            registration = unsaved.register(Words.changeType.string) { await self.flush() }
        }
        if current == nil, reading == nil { loadCurrent() }
    }

    /// The sheet's view went: it makes the change with what was typed, and what it cannot keep is reported and stays on
    /// the list.
    ///
    /// After Cancel, Change Type or a dismissal the person chose, the sheet is off the list already, and this only stops
    /// a read.
    @discardableResult
    func disappear() -> Task<Void, Never>? {
        isShown = false
        reading?.cancel()
        reading = nil
        guard let registration else { return nil }
        self.registration = nil
        let typed = typedText
        return unsaved.letGo(registration, text: { typed })
    }

    /// What was typed, a line for each field, to report when it cannot be kept; `nil` when nothing was typed.
    private var typedText: String? {
        let lines = fields.compactMap { field -> String? in
            let value = Self.cleaned(values[field.name] ?? "")
            return value.isEmpty ? nil : "\(field.label): \(value)"
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Changes the type, and closes the sheet when it is changed.
    func submit() async {
        guard canSubmit else { return }
        if let reason = await write() { failure = reason } else { finish() }
    }

    /// Closes the sheet and keeps nothing.
    func cancel() {
        values = [:]
        failure = nil
        finish()
    }

    /// The person dismissed the sheet other than by its buttons, such as with Escape: it keeps nothing, as Cancel.
    ///
    /// A change already under way is not taken back, so the sheet stays on the list and its view going waits for the
    /// change and reports what it cannot keep.
    func dismissedByPerson() {
        guard saving == nil else { return }
        cancel()
    }

    private func loadCurrent() {
        isReading = true
        failure = nil
        reading = Task {
            do {
                let type = try await readCurrent()
                guard !Task.isCancelled else { return }
                current = type
                isReading = false
                selected = type
            } catch {
                guard !Task.isCancelled else { return }
                isReading = false
                failure = Words.reason(error)
            }
        }
    }

    private func loadFields() {
        reading?.cancel()
        guard !selected.isEmpty, selected != current else {
            needed = []
            isReading = false
            return
        }
        let type = selected
        isReading = true
        failure = nil
        reading = Task {
            defer { if type == selected { isReading = false } }
            do {
                let fields = try await read(type)
                guard !Task.isCancelled, type == selected else { return }
                needed = fields
                values = values.filter { name, _ in fields.contains { $0.name == name } }
            } catch {
                guard !Task.isCancelled, type == selected else { return }
                needed = []
                failure = Words.reason(error)
            }
        }
    }

    /// Saves what is typed because the app is about to quit or sign out, or the sheet went.
    ///
    /// A change under way is waited for, and its failure stops the quit.
    private func flush() async -> FlushOutcome {
        if let saving { return await saving.value.map { .failed(reason: $0) } ?? .kept }
        guard hasText, current != nil, !selected.isEmpty, selected != current else { return .nothingToSave }
        if let missing { return .failed(reason: Words.fieldNeeded(missing.label)) }
        guard let reason = await write() else {
            finish()
            return .kept
        }
        failure = reason
        return .failed(reason: reason)
    }

    private func write() async -> String? {
        isSaving = true
        failure = nil
        let type = selected
        let typed = values.mapValues(Self.cleaned)
        let task = Task { await save(type, typed) }
        saving = task
        let reason = await task.value
        saving = nil
        isSaving = false
        return reason
    }

    private func finish() {
        values = [:]
        reading?.cancel()
        reading = nil
        if let registration { unsaved.unregister(registration) }
        registration = nil
        if isShown { close() }
    }

    static func cleaned(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
