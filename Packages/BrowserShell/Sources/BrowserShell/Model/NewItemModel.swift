import BrowserCore
import Foundation
import Observation

import enum Marfa.Tier

/// A new item on its own page, before it is made: its title, where it lands, its fields and its text.
///
/// It never adds by itself. While it holds anything the person typed or chose it is registered with ``UnsavedText``,
/// from the moment it is made, before anything waits: a quit or a sign-out lists it, and when its page goes without Add
/// or a confirmed Cancel, what was typed is reported with Copy Text and stays listed until the person reads the
/// report. Cancel, once the person confirms it, keeps nothing.
///
/// From the start of Add until the page goes, nothing on it changes (``isLocked``), so nothing typed after Add is taken
/// and then lost when the page turns into the item's page.
///
/// The title and the text are held byte for byte, as typed, and sent so.
@MainActor
@Observable
final class NewItemModel: Identifiable {
    /// Where the keyboard is asked to go.
    enum Field: Hashable {
        case title
        /// A property of the type, by name.
        case field(String)
        case text
    }

    /// The field the page asks to give the keyboard to, with a number that is new for each ask.
    struct KeyboardRequest: Equatable {
        var field: Field
        var number: Int
    }

    let id = UUID()
    /// The identifier of the type made, such as `core.note`.
    let type: String
    /// The type's name, such as Plant.
    let typeName: String

    /// The title, which refuses a change while the page is locked.
    var title: String {
        get { heldTitle }
        set {
            guard !isLocked else { return }
            heldTitle = newValue
            changed()
            // A title removed from a type that takes none goes with its field, which had the keyboard.
            if !showsTitle { titleSubmitted() }
        }
    }
    /// The item's text, sent as the type's body field, which refuses a change while the page is locked.
    var text: String {
        get { heldText }
        set {
            guard !isLocked else { return }
            heldText = newValue
            changed()
        }
    }
    /// The fields of the type that have the keyboard, by name.
    ///
    /// A field that loses it after another took it has no say over the other's.
    private var fieldsInHand: Set<String> = []
    /// Whether a field of the type has the keyboard, so Escape is the field's and not Cancel's.
    var isInField: Bool { !fieldsInHand.isEmpty }

    /// Records that a field of the type took the keyboard or gave it up.
    func field(_ name: String, holdsKeyboard: Bool) {
        if holdsKeyboard {
            fieldsInHand.insert(name)
        } else {
            fieldsInHand.remove(name)
        }
    }
    private var heldTitle: String
    private var heldText: String
    private(set) var tier: Tier
    private(set) var tags: [String]
    /// The IDs of the collections the item joins.
    private(set) var collections: [String]
    /// The ID of the item the new one goes beneath.
    private(set) var parent: String?
    private(set) var properties: [String: PropertyEntry]
    /// The names of the collections and the parent, by ID.
    private(set) var names: [String: String]
    /// What the type asks of a new item, or `nil` until it is read.
    private(set) var form: NewItemForm?
    /// Why the type could not be read or the last Add failed, in words to show.
    private(set) var failure: String?
    private(set) var isAdding = false
    /// The item once it is made.
    private(set) var made: MadeItem?
    private(set) var keyboard: KeyboardRequest?
    /// Where the caret was in the title when Add locked the page, as a range of the title's UTF-16 text.
    ///
    /// It is `nil` when the title did not have the keyboard. The item's page puts the caret back there, so adding an
    /// item from its title leaves the person where they were.
    var titleCaret: Range<Int>?

    /// The draft with nothing the person typed or chose: what is there is where the page started.
    @ObservationIgnored private var start: NewItemDraft
    @ObservationIgnored private let maker: any ItemMaking
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private var registration: UnsavedText.Registration?
    @ObservationIgnored private var adding: Task<Result<MadeItem, any Error>, Never>?
    @ObservationIgnored private var formRead: Task<Void, Never>?
    @ObservationIgnored private var discarded = false
    @ObservationIgnored private var viewsShown = 0

    /// - Parameters:
    ///   - draft: What the page starts with: the type, the tier and the collection of the place shown, or what Quick
    ///     Add hands on.
    ///   - start: The same draft without anything the person typed or chose, so Cancel with nothing more closes at once.
    ///   - names: The names of the collections and the parent the draft names, by ID.
    ///   - typeName: The type's name, such as Plant.
    init(
        draft: NewItemDraft, start: NewItemDraft, names: [String: String], typeName: String, maker: any ItemMaking,
        unsaved: UnsavedText
    ) {
        type = draft.type
        self.typeName = typeName
        heldTitle = draft.title
        heldText = draft.body
        tier = draft.tier
        tags = draft.tags
        collections = draft.collections
        parent = draft.parent
        properties = draft.properties
        self.names = names
        self.start = start
        self.maker = maker
        self.unsaved = unsaved
        keyboard = KeyboardRequest(field: .title, number: 1)
        // Before anything waits: Quick Add has let go of the words it hands on.
        keepRegistration()
    }

    // MARK: What it holds

    /// What Add would make now.
    var draft: NewItemDraft {
        NewItemDraft(
            type: type, title: title, properties: properties, body: text, tags: tags, tier: tier,
            collections: collections, parent: parent)
    }

    /// Whether the page holds anything the person typed or chose that would be lost if it went.
    var holdsWords: Bool {
        let now = draft
        return now.title != start.title || now.body != start.body || now.tags != start.tags
            || now.collections != start.collections || now.parent != start.parent
            || Self.given(now.properties) != Self.given(start.properties)
    }

    /// Why Add is not available, or `nil` where it is or the type is still being read.
    var problem: NewItemProblem? {
        guard let form else { return nil }
        return draft.problems(in: form).first
    }

    /// Why Add is dimmed, in words for its tip.
    var addReason: String? {
        if let problem { return Words.newItemProblem(problem) }
        return form == nil ? failure : nil
    }

    var canAdd: Bool { form != nil && problem == nil && !isAdding && made == nil }

    /// Whether nothing on the page can change, from the start of Add until the page goes.
    ///
    /// So nothing typed after Add is taken and then lost with the page. A failed Add unlocks it.
    var isLocked: Bool { isAdding || made != nil }

    /// Whether Cancel is available: not while locked, since Cancel can't stop the create.
    var canCancel: Bool { !isLocked }

    /// Whether closing the window asks first.
    ///
    /// Not while locked: Discard can't stop the create, and what an Add under way fails to make is reported when the
    /// page goes.
    var asksBeforeClosing: Bool { holdsWords && !isLocked }

    /// The fields the type requires, besides its title and text, in the catalog's order: the rows under the title.
    var requiredFields: [NewItemField] { form?.required ?? [] }

    /// The type's other fields, for the panel.
    var otherFields: [NewItemField] { form?.fields.filter { !$0.required } ?? [] }

    /// Whether the panel lists the fields that hold no value.
    ///
    /// A new item holds none yet, so the panel starts by listing them all, and the person can hide the empty ones.
    var showsEmptyFields = true

    /// The fields the panel lists: every one while the empty ones show, otherwise those holding a value and the one
    /// being changed, named by `editing`.
    func panelFields(editing: String?) -> [NewItemField] {
        let fields = form?.fields ?? []
        return fields.filter { showsEmptyFields || $0.name == editing || holdsValue($0) }
    }

    /// How many of the panel's fields hold a value.
    var filledFieldCount: Int { (form?.fields ?? []).filter(holdsValue).count }

    private func holdsValue(_ field: NewItemField) -> Bool {
        properties[field.name].flatMap(Self.words) != nil
    }

    /// Whether the type has a field for text.
    var hasText: Bool { form?.bodyField != nil }

    /// Whether the page shows the title: the type has a title field, or is not read yet, or a title is typed, which
    /// stays to be removed since Add takes none.
    var showsTitle: Bool { form.map { $0.titleField != nil } ?? true || !title.isEmpty }

    /// The number the field is asked for by, or `nil` when it is not the one asked for.
    func keyboardRequest(for field: Field) -> Int? {
        keyboard?.field == field ? keyboard?.number : nil
    }

    // MARK: Changing it

    // Each change is refused while the page is locked.

    func setTier(_ tier: Tier) {
        guard !isLocked else { return }
        self.tier = tier
        changed()
    }

    func setTag(_ name: String, on: Bool) {
        guard !isLocked else { return }
        if on, !tags.contains(name) { tags.append(name) }
        if !on { tags.removeAll { $0 == name } }
        changed()
    }

    /// Joins the collection, or leaves it.
    func toggle(collection id: String, name: String) {
        guard !isLocked else { return }
        if let index = collections.firstIndex(of: id) {
            collections.remove(at: index)
        } else {
            collections.append(id)
            names[id] = name
        }
        changed()
    }

    /// Joins a collection made from the page.
    func join(collection id: String, name: String) {
        guard !isLocked, !collections.contains(id) else { return }
        collections.append(id)
        names[id] = name
        changed()
    }

    func set(_ field: String, to entry: PropertyEntry?) {
        guard !isLocked else { return }
        properties[field] = entry
        changed()
    }

    /// Return in the title: the keyboard goes to the text, or to the first required field where the type has no text.
    func titleSubmitted() {
        if hasText {
            ask(.text)
        } else if let first = requiredFields.first {
            ask(.field(first.name))
        }
    }

    /// Gives the keyboard to `field`.
    func ask(_ field: Field) {
        keyboard = KeyboardRequest(field: field, number: (keyboard?.number ?? 0) + 1)
    }

    /// ⌘↩ while Add is dimmed: the keyboard goes to the first thing missing.
    func showFirstMissing() {
        guard let field = firstMissing else { return }
        ask(field)
    }

    /// The first thing Add waits for, in the page's order: the title, the fields, then the text.
    var firstMissing: Field? {
        guard let form else { return nil }
        if (form.titleRequired && !draft.hasTitle) || (form.titleField == nil && draft.hasTitle) { return .title }
        for field in form.fields {
            var hasValue = false
            if let entry = properties[field.name] {
                do throws(PropertyEntryProblem) {
                    hasValue = try field.kind.value(for: entry) != nil
                } catch {
                    return .field(field.name)
                }
            }
            if field.required, !hasValue { return .field(field.name) }
        }
        if draft.problems(in: form).contains(.needsText) { return .text }
        return nil
    }

    // MARK: Adding

    /// Makes the item.
    ///
    /// A failure leaves everything typed in place, with why. While something is missing, the keyboard goes to it and
    /// nothing is made.
    ///
    /// - Returns: The item made, or `nil`.
    @discardableResult
    func add() async -> MadeItem? {
        guard !isAdding, made == nil, form != nil else { return nil }
        guard canAdd else {
            showFirstMissing()
            return nil
        }
        let draft = draft
        titleCaret = nil
        isAdding = true
        failure = nil
        let task = Task { [maker] () -> Result<MadeItem, any Error> in
            do { return .success(try await maker.make(draft)) } catch { return .failure(error) }
        }
        adding = task
        let result = await task.value
        adding = nil
        isAdding = false
        switch result {
        case .success(let item):
            made = item
            if let registration { unsaved.unregister(registration) }
            registration = nil
            return item
        case .failure(let error):
            failure = Words.makingProblem(error)
            titleCaret = nil
            return nil
        }
    }

    // MARK: Showing and going

    /// The page appeared: it reads the type's form.
    func appear() {
        viewsShown += 1
        if form == nil, formRead == nil { readForm() }
    }

    /// The page’s view went.
    ///
    /// When no view of it shows a moment later, such as when its window closed, what was typed is reported, never
    /// added. A view drawn again in another place shows it at once, and reports nothing.
    ///
    /// - Returns: The task that decides and, when it reports, ends once the report is told, for a caller that waits
    ///   for it.
    @discardableResult
    func disappear() -> Task<Void, Never> {
        viewsShown -= 1
        return Task { [weak self] in
            await Task.yield()
            guard let self, self.viewsShown <= 0 else { return }
            await self.letGo()?.value
        }
    }

    /// What was typed is reported through ``UnsavedText/letGo(_:item:text:)`` and stays listed until it is read.
    @discardableResult
    func letGo() -> Task<Void, Never>? {
        formRead?.cancel()
        guard let registration else { return nil }
        self.registration = nil
        return unsaved.letGo(registration, item: Words.newType(typeName), text: { [weak self] in self?.typedText })
    }

    /// The person chose to leave it, with Cancel or a move away, and confirmed it.
    ///
    /// Nothing is kept or reported.
    func discard() {
        discarded = true
        formRead?.cancel()
        if let registration { unsaved.unregister(registration) }
        registration = nil
    }

    // MARK: Keeping what was typed

    private func changed() {
        keepRegistration()
    }

    /// Registers while anything is typed or chosen, and lets go once nothing is.
    private func keepRegistration() {
        guard !discarded, made == nil else { return }
        if holdsWords, registration == nil {
            // Held strongly: what was typed must outlive the page until it is added or reported.
            registration = unsaved.register(Words.newType(typeName), flush: { await self.flush() })
        } else if !holdsWords, !isAdding, let registration {
            unsaved.unregister(registration)
            self.registration = nil
        }
    }

    /// What a quit, a sign-out or the page going hears: an Add under way is waited for, and anything else typed is not
    /// added, because the page adds only when the person chooses Add.
    private func flush() async -> FlushOutcome {
        if let adding {
            switch await adding.value {
            case .success: return .kept
            case .failure(let error): return .failed(reason: Words.makingProblem(error))
            }
        }
        if made != nil { return .kept }
        return holdsWords ? .failed(reason: Words.newItemNotAdded.string) : .nothingToSave
    }

    /// What was typed, for the person to copy: the title, each field and the tags, then the text as it is.
    var typedText: String? {
        var lines: [String] = []
        if !title.isEmpty { lines.append(title) }
        let labels = Dictionary((form?.fields ?? []).map { ($0.name, $0.label) }, uniquingKeysWith: { a, _ in a })
        for name in properties.keys.sorted() {
            guard let words = properties[name].flatMap(Self.words) else { continue }
            lines.append("\(labels[name] ?? name): \(words)")
        }
        if !tags.isEmpty { lines.append("\(Words.tags.string): \(tags.joined(separator: ", "))") }
        let head = lines.joined(separator: "\n")
        if text.isEmpty { return head.isEmpty ? nil : head }
        return head.isEmpty ? text : head + "\n\n" + text
    }

    private func readForm() {
        let type = type
        formRead = Task { [weak self, maker] in
            do {
                let form = try await maker.form(for: type)
                self?.take(form)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.failure = Words.makingProblem(error)
                self.formRead = nil
            }
        }
    }

    /// A required switch starts off, which is a value: a switch has no state that is none.
    private func take(_ form: NewItemForm) {
        for field in form.required where field.kind == .boolean && properties[field.name] == nil {
            properties[field.name] = .flag(false)
            start.properties[field.name] = .flag(false)
        }
        self.form = form
        failure = nil
        // The title the keyboard was asked to goes, so the keyboard goes where Return in it would have sent it.
        if !showsTitle, keyboard?.field == .title { titleSubmitted() }
    }

    /// The values the person gave, without a text field left empty.
    private static func given(_ properties: [String: PropertyEntry]) -> [String: PropertyEntry] {
        properties.filter { if case .text(let text) = $0.value { !text.isEmpty } else { true } }
    }

    /// A value in words, as the panel shows it, or `nil` for none.
    static func words(_ entry: PropertyEntry) -> String? {
        switch entry {
        case .text(let text): text.isEmpty ? nil : text
        case .date(let date): date.formatted(date: .abbreviated, time: .shortened)
        case .day(let date): date.formatted(date: .abbreviated, time: .omitted)
        case .flag(let flag): flag ? Words.yes.string : Words.no.string
        }
    }
}
