import BrowserCore
import BrowserDesign
import Foundation
import Observation
import SwiftUI

import enum Marfa.Tier

/// Quick Add: a new item from one line, with what it is linked to as chips after the title.
///
/// The line is the title, then the chips, then the end, where `#` adds a tag, `@` a parent or a collection and `/` a
/// property of the type. The cursor moves across the chips as it moves across words, as the Mac's token fields do.
///
/// It never adds by itself. While it holds anything typed it is registered with ``UnsavedText``: a quit or a sign-out
/// lists it, and when its view goes without Add or Esc, what was typed is reported with Copy Text and stays listed until
/// the person reads the report. Esc keeps nothing, as the person chose.
///
/// It needs no window: whatever hosts it gives it a maker and what to do once an item is added.
@MainActor
@Observable
public final class QuickAddModel {
    /// Where the cursor is.
    public enum Cursor: Hashable, Sendable {
        /// In the title.
        case title
        /// On a chip, which is chosen.
        case chip(Int)
        /// After the last chip.
        case end
    }

    /// A place Tab can put the keyboard while it moves focus, in the order Tab visits them.
    public enum Stop: Hashable, Sendable, CaseIterable {
        /// The line: the title, or the field after the chips.
        case line
        /// The type pill.
        case type
        /// The pop-up that says where the item lands.
        case tier
        /// Add Text, where it is offered.
        case addText
        case add
        case addAndOpen
    }

    /// What `#`, `@` and `/` start.
    public enum Prefix: Character, Sendable, CaseIterable {
        case tag = "#"
        case link = "@"
        case property = "/"
    }

    /// What a chip adds to the item.
    public enum ChipKind: Hashable, Sendable {
        case tag(String)
        case parent(id: String)
        case collection(id: String)
        case property(name: String)
    }

    /// One chip: what it adds, its label and its value as shown.
    public struct Chip: Hashable, Sendable, Identifiable {
        public let id = UUID()
        public var kind: ChipKind
        public var label: String
        public var value: String
    }

    /// A chip being typed at the line's end.
    public struct Token: Hashable, Sendable {
        public var prefix: Prefix
        /// The field whose value is being typed, once `/` has chosen one.
        public var field: NewItemField?
        public var words: String
        /// Whether a space before the prefix separated it from the title, so it goes when the chip is made.
        var separated: Bool
        /// The chip this token changes, with its place, put back by Esc.
        var editing: (index: Int, chip: Chip)?

        public static func == (lhs: Token, rhs: Token) -> Bool {
            lhs.prefix == rhs.prefix && lhs.field == rhs.field && lhs.words == rhs.words
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(prefix)
            hasher.combine(field)
            hasher.combine(words)
        }
    }

    /// One row of what matches the token.
    public struct Match: Hashable, Sendable, Identifiable {
        public enum Kind: Hashable, Sendable {
            case tag(String)
            /// A tag not in the Marfa yet, made from the words typed.
            case newTag(String)
            case item(id: String, type: String)
            case field(NewItemField)
            case choice(String)
        }

        public var kind: Kind
        public var title: String
        /// The quiet words at the row's end, such as the item's type.
        public var detail: String?
        public var id: Kind { kind }
    }

    /// An item Quick Add can offer as a parent or a collection with nothing typed, such as the one open.
    public struct Offer: Hashable, Sendable {
        public var id: String
        public var type: String
        public var title: String

        public init(id: String, type: String, title: String) {
            self.id = id
            self.type = type
            self.title = title
        }
    }

    /// The most types the Type row offers before More.
    public static let offeredTypes = 5
    /// The most offers a row shows.
    public static let offered = 5
    /// The rows of matches, which keep their room while they show.
    public static let matchRows = 3

    public private(set) var type: String
    /// The title, as typed.
    ///
    /// A field writes its text back unchanged as it takes it from the model, so only a change counts as typing.
    public var title: String = "" {
        didSet { if title != oldValue { titleChanged(from: oldValue) } }
    }
    /// What the field at the line's end holds: a token's words while one is typed.
    public var endText: String = "" {
        didSet { if endText != oldValue { endTextChanged() } }
    }
    public private(set) var chips: [Chip] = []
    public private(set) var token: Token?
    public private(set) var cursor: Cursor = .title
    /// Which of Quick Add's controls Tab has moved the keyboard to, while Tab moves focus.
    public private(set) var stop: Stop = .line
    public private(set) var tier: Tier
    /// What the type asks of a new item, or `nil` until it is read.
    public private(set) var form: NewItemForm?
    public private(set) var matches: [Match] = []
    /// The match Return chooses.
    public private(set) var chosenMatch = 0
    /// Why the last Add failed, or why the type cannot be made, in words to show.
    public private(set) var failure: String?
    public private(set) var isAdding = false

    @ObservationIgnored private let maker: any ItemMaking
    @ObservationIgnored private let search: (any ItemSearch)?
    @ObservationIgnored private let firstType: String
    @ObservationIgnored private let names: TypeNames
    @ObservationIgnored private let types: [TypeEntry]
    @ObservationIgnored private let tags: [TagUse]
    @ObservationIgnored private let recent: RecentTypes
    @ObservationIgnored private let offers: [Offer]
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private let onAdded: @MainActor (MadeItem, NewItemDraft, Bool) -> Void
    @ObservationIgnored private let onClose: @MainActor () -> Void
    @ObservationIgnored private let onAddText: (@MainActor (NewItemDraft, _ names: [String: String]) -> Void)?
    /// Whether Tab moves focus through Quick Add's controls.
    ///
    /// With Full Keyboard Access on, Tab is the Mac's way to every control. Off, Tab moves through the types.
    @ObservationIgnored var tabMovesFocus: @MainActor () -> Bool = { NSApplication.shared.isFullKeyboardAccessEnabled }
    @ObservationIgnored private var registration: UnsavedText.Registration?
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var adding: Task<Result<MadeItem, any Error>, Never>?
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private var formRead: Task<Void, Never>?
    @ObservationIgnored private var settingText = false
    /// The words `matches` were found for, which lag what is typed while a search is under way.
    @ObservationIgnored private var matchedWords: String?
    /// The Add a key started, which a test waits for.
    @ObservationIgnored var action: Task<Void, Never>?

    /// - Parameters:
    ///   - type: The type to make at first.
    ///   - tier: Where the item lands at first.
    ///   - types: The catalog.
    ///   - tags: The tags in use, most used first, for the Tag row.
    ///   - recent: The types made most recently, for the Type row.
    ///   - offers: The items offered as a parent or a collection with nothing typed.
    ///   - search: Finds the items `@` matches, or `nil` where it cannot.
    ///   - onAdded: The item is made: the item, the draft it was made from, and whether the person asked to open it.
    ///   - onClose: Quick Add closes.
    ///   - onAddText: Opens the new item’s page with what was typed and the names of the parent and the collections
    ///     its chips name, by ID, or `nil` where there is no page to open.
    public init(
        type: String, tier: Tier = .library, types: [TypeEntry], tags: [TagUse], recent: RecentTypes,
        offers: [Offer] = [], maker: any ItemMaking, search: (any ItemSearch)?, unsaved: UnsavedText,
        onAdded: @escaping @MainActor (MadeItem, NewItemDraft, Bool) -> Void,
        onClose: @escaping @MainActor () -> Void,
        onAddText: (@MainActor (NewItemDraft, _ names: [String: String]) -> Void)? = nil
    ) {
        self.type = type
        firstType = type
        self.tier = tier
        names = TypeNames(types)
        var seen = Set<String>()
        self.types = types.filter { $0.creatable && seen.insert($0.id).inserted }
        self.tags = tags.sorted { ($0.count ?? 0) > ($1.count ?? 0) }
        self.recent = recent
        self.offers = offers
        self.maker = maker
        self.search = search
        self.unsaved = unsaved
        self.onAdded = onAdded
        self.onClose = onClose
        self.onAddText = onAddText
    }

    // MARK: What it shows

    /// The types the Type row offers, in an order that holds while ⇥ moves through them: the first type, those made
    /// most recently, then the catalog's, with the type chosen from More in the last place.
    public var typeOffers: [TypeEntry] {
        let creatable = Set(types.map(\.id))
        var ids: [String] = []
        for id in [firstType] + recent.types + types.map(\.id) where creatable.contains(id) && !ids.contains(id) {
            ids.append(id)
        }
        var offered = Array(ids.prefix(Self.offeredTypes))
        if !offered.contains(type), creatable.contains(type) { offered[offered.count - 1] = type }
        return offered.compactMap { names.entry($0) }
    }

    /// Every type that can be made, by name, for the pill's menu.
    public var allTypes: [TypeEntry] {
        types.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    public var typeEntry: TypeEntry? { names.entry(type) }

    /// A type's name in the singular.
    public func label(of type: String) -> String { names.label(type) }

    /// A type's icon and the family it is drawn in.
    func icon(of type: String) -> QuickAddIcon {
        QuickAddIcon(names.entry(type)?.icon, family: names.family(type))
    }

    /// The tags the Tag row offers, most used first, without those already chosen.
    public var tagOffers: [String] {
        let chosen = Set(draft.tags)
        return tags.map(\.name).filter { !chosen.contains($0) }.prefix(Self.offered).map { $0 }
    }

    /// The items the Parent row offers with nothing typed.
    public var linkOffers: [Offer] { offers }

    /// The fields the Property row offers: the type's own, without those already given.
    public var propertyOffers: [NewItemField] {
        let given = Set(chips.compactMap { if case .property(let name) = $0.kind { name } else { nil } })
        return (form?.fields ?? []).filter { !given.contains($0.name) && Self.typed($0.kind) }
    }

    /// What Add would make now.
    public var draft: NewItemDraft {
        var draft = NewItemDraft(type: type, title: title, tier: tier)
        for chip in chips {
            switch chip.kind {
            case .tag(let name): draft.tags.append(name)
            case .parent(let id): draft.parent = id
            case .collection(let id): draft.collections.append(id)
            case .property(let name): draft.properties[name] = .text(chip.value)
            }
        }
        return draft
    }

    /// Why Add is not available, or `nil` where it is.
    public var problem: NewItemProblem? {
        guard let form else { return nil }
        return draft.problems(in: form, needsTitle: true).first
    }

    /// Whether Add and Add and Open are available.
    public var canAdd: Bool { form != nil && problem == nil && !isAdding }

    /// Whether Add Text is offered.
    public var offersAddText: Bool { onAddText != nil }

    /// Whether Quick Add holds anything typed or chosen that would be lost if it went.
    public var holdsWords: Bool { draft.holdsSomething || token != nil || !endText.isEmpty }

    // MARK: Showing and going

    /// The view appeared: it reads the type's form.
    public func appear() {
        isShown = true
        readForm()
        keepRegistration()
    }

    /// The view went without Add or Esc, such as with its window: what was typed is reported, never added.
    @discardableResult
    public func disappear() -> Task<Void, Never>? {
        isShown = false
        searching?.cancel()
        guard let registration else { return nil }
        self.registration = nil
        return unsaved.letGo(registration, text: { [weak self] in self?.typedText })
    }

    /// Esc with nothing to back out of: closes and keeps nothing, as the person chose.
    public func cancel() {
        guard !isAdding else { return }
        clear()
        onClose()
    }

    /// A click outside Quick Add closes it only when nothing is typed, so nothing is lost by a stray click.
    public func clickedOutside() {
        guard !holdsWords else { return }
        cancel()
    }

    // MARK: Choosing

    /// Makes the item a `type` from now on.
    ///
    /// Chips the new type has no field for stay, and say so as Add's reason.
    public func choose(type id: String) {
        guard id != type, names.entry(id)?.creatable == true else { return }
        type = id
        form = nil
        readForm()
    }

    public func setTier(_ tier: Tier) {
        self.tier = tier
    }

    /// Adds what an offer in a key row names, as if it were typed and chosen.
    public func choose(tag name: String) {
        addChip(.tag(name), label: Words.quickAddTag, value: name)
        finishToken()
    }

    public func choose(offer: Offer) {
        commit(.item(id: offer.id, type: offer.type), title: offer.title)
    }

    /// Starts typing a value for `field`, as `/` and its name do.
    public func choose(field: NewItemField) {
        token = Token(prefix: .property, field: field, words: "", separated: false)
        setEndText("")
        cursor = .end
        refreshMatches()
    }

    /// Chooses a match, as Return does on it.
    public func choose(match index: Int) {
        guard matches.indices.contains(index) else { return }
        chosenMatch = index
        commitChosen()
    }

    /// Chooses the chip at `index`, or puts the cursor in the title or at the end.
    public func place(_ cursor: Cursor) {
        if case .chip(let index) = cursor, !chips.indices.contains(index) { return }
        self.cursor = cursor
    }

    // MARK: Keys

    /// Answers a key, and says whether it did; a key it does not answer goes to the field.
    ///
    /// - Parameter caretAtEnd: Whether the title's caret is after its last character.
    @discardableResult
    public func press(_ key: QuickAddKey, caretAtEnd: Bool = true) -> Bool {
        if isAdding { return true }
        switch key {
        case .left: return left()
        case .right: return right(caretAtEnd: caretAtEnd)
        case .delete: return delete()
        case .up: return moveMatch(-1)
        case .down: return moveMatch(1)
        case .returnKey: return returnKey()
        case .shiftReturn:
            addText()
            return true
        case .commandReturn:
            action = Task { await add(open: true) }
            return true
        case .escape: return escape()
        case .tab: return tabMovesFocus() ? moveStop(1) : nextType(1)
        case .shiftTab: return tabMovesFocus() ? moveStop(-1) : nextType(-1)
        case .optionTab:
            tier = tier == .library ? .feed : .library
            return true
        }
    }

    private func left() -> Bool {
        switch cursor {
        case .title: return false
        case .chip(let index):
            cursor = index > 0 ? .chip(index - 1) : .title
            return true
        case .end:
            if token != nil, !endText.isEmpty { return false }
            if token != nil { return true }
            cursor = chips.isEmpty ? .title : .chip(chips.count - 1)
            return true
        }
    }

    private func right(caretAtEnd: Bool) -> Bool {
        switch cursor {
        case .title:
            guard caretAtEnd, !chips.isEmpty else { return false }
            cursor = .chip(0)
            return true
        case .chip(let index):
            cursor = index < chips.count - 1 ? .chip(index + 1) : .end
            return true
        case .end: return false
        }
    }

    private func delete() -> Bool {
        switch cursor {
        case .title: return false
        case .chip(let index):
            chips.remove(at: index)
            cursor = index > 0 ? .chip(index - 1) : .title
            changed()
            return true
        case .end:
            if let token {
                guard endText.isEmpty else { return false }
                if let editing = token.editing { chips.insert(editing.chip, at: min(editing.index, chips.count)) }
                self.token = nil
                matches = []
                cursor = .end
                changed()
                return true
            }
            cursor = chips.isEmpty ? .title : .chip(chips.count - 1)
            return true
        }
    }

    private func returnKey() -> Bool {
        if token != nil {
            finishTypedChip()
            return true
        }
        if case .chip(let index) = cursor {
            reopen(index)
            return true
        }
        action = Task { await add(open: false) }
        return true
    }

    private func escape() -> Bool {
        if let token {
            if let editing = token.editing {
                chips.insert(editing.chip, at: min(editing.index, chips.count))
            } else {
                // The words go back into the title as typed, so nothing typed is lost.
                setTitle(title + String(token.prefix.rawValue) + endText)
            }
            self.token = nil
            setEndText("")
            matches = []
            cursor = token.editing == nil ? .title : .end
            changed()
            return true
        }
        if case .chip = cursor {
            cursor = .end
            return true
        }
        cancel()
        return true
    }

    private func moveMatch(_ step: Int) -> Bool {
        let shown = min(matches.count, Self.matchRows)
        guard token != nil, shown > 0 else { return false }
        chosenMatch = (chosenMatch + step + shown) % shown
        return true
    }

    /// The places Tab visits.
    ///
    /// They are the line, the type, where the item lands, Add Text where offered, then Add and Add and Open while they
    /// are available. Tab goes round, so the keyboard never leaves Quick Add.
    public var stops: [Stop] {
        var stops: [Stop] = [.line, .type, .tier]
        if offersAddText { stops.append(.addText) }
        if canAdd { stops += [.add, .addAndOpen] }
        return stops
    }

    /// Puts the keyboard on `stop`, as a click or Tab does; one that is not available puts it on the line.
    public func place(stop: Stop) {
        self.stop = stops.contains(stop) ? stop : .line
    }

    private func moveStop(_ step: Int) -> Bool {
        let stops = stops
        let index = stops.firstIndex(of: stop) ?? 0
        stop = stops[(index + step + stops.count) % stops.count]
        return true
    }

    private func nextType(_ step: Int) -> Bool {
        let offers = typeOffers.map(\.id)
        guard !offers.isEmpty else { return true }
        let index = offers.firstIndex(of: type) ?? -step
        choose(type: offers[(index + step + offers.count) % offers.count])
        return true
    }

    // MARK: Adding

    /// Makes the item, and closes once it is made.
    ///
    /// A chip being typed is finished first, as Return finishes it; while one is left open with nothing to choose,
    /// nothing is made. A failure leaves everything typed in place, with why.
    public func add(open: Bool) async {
        guard !isAdding, finishTypedChip(), canAdd else { return }
        let draft = draft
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
        case .success(let made):
            recent.made(draft.type)
            clear()
            onAdded(made, draft, open)
        case .failure(let error):
            failure = Words.makingProblem(error)
        }
    }

    /// Hands what was typed to the new item's page, and closes.
    ///
    /// A chip being typed is finished first; while one is left open with nothing to choose, nothing is handed on.
    public func addText() {
        guard let onAddText, !isAdding, finishTypedChip() else { return }
        let draft = draft
        var names: [String: String] = [:]
        for chip in chips {
            switch chip.kind {
            case .parent(let id), .collection(let id): names[id] = chip.value
            case .tag, .property: break
            }
        }
        clear()
        onAddText(draft, names)
    }

    // MARK: Typing

    private func titleChanged(from old: String) {
        guard !settingText else { return }
        failure = nil
        let typedOne = title.count == old.count + 1 && title.hasPrefix(old)
        if typedOne, let last = title.last, let prefix = Prefix(rawValue: last),
            old.isEmpty || old.last?.isWhitespace == true
        {
            setTitle(old)
            token = Token(prefix: prefix, field: nil, words: "", separated: old.last == " ")
            setEndText("")
            cursor = .end
            refreshMatches()
        } else {
            cursor = .title
        }
        changed()
    }

    private func endTextChanged() {
        guard !settingText else { return }
        failure = nil
        if var token {
            token.words = endText
            self.token = token
            refreshMatches()
        } else if let first = endText.first {
            if let prefix = Prefix(rawValue: first) {
                token = Token(prefix: prefix, field: nil, words: "", separated: false)
                setEndText(String(endText.dropFirst()))
                token?.words = endText
                refreshMatches()
            } else {
                // Words typed after the chips belong to the title.
                setTitle(title + endText)
                setEndText("")
                cursor = .title
            }
        }
        changed()
    }

    private func reopen(_ index: Int) {
        let chip = chips.remove(at: index)
        let prefix: Prefix
        var field: NewItemField?
        switch chip.kind {
        case .tag: prefix = .tag
        case .parent, .collection: prefix = .link
        case .property(let name):
            prefix = .property
            field = form?.field(name)
        }
        token = Token(prefix: prefix, field: field, words: chip.value, separated: false, editing: (index, chip))
        setEndText(chip.value)
        cursor = .end
        refreshMatches()
        changed()
    }

    // MARK: Matches

    private func refreshMatches() {
        searching?.cancel()
        guard let token else {
            matches = []
            return
        }
        let words = token.words
        switch token.prefix {
        case .tag: setMatches(tagMatches(words))
        case .property:
            if let field = token.field {
                if case .choice(let choices) = field.kind {
                    setMatches(
                        choices.map(\.value).filter { Self.matches($0, words) }.map {
                            Match(kind: .choice($0), title: $0)
                        })
                } else {
                    setMatches([])
                }
            } else {
                setMatches(
                    propertyOffers.filter { Self.matches($0.label, words) }.map {
                        Match(kind: .field($0), title: $0.label)
                    })
            }
        case .link:
            if Self.isBlank(words) {
                setMatches(offers.map(itemMatch))
            } else {
                searchItems(words)
            }
        }
    }

    private func tagMatches(_ words: String) -> [Match] {
        let chosen = Set(draft.tags)
        let found = tags.map(\.name).filter { !chosen.contains($0) && Self.matches($0, words) }
        var rows = found.map { Match(kind: .tag($0), title: $0) }
        let name = TagName.cleaned(words)
        if !name.isEmpty, !found.contains(name), !chosen.contains(name), TagName.problem(with: name) == nil {
            rows.append(Match(kind: .newTag(name), title: Words.quickAddNewTag(name)))
        }
        return rows
    }

    /// Searches after a short pause, and keeps the rows shown until the new ones arrive.
    private func searchItems(_ words: String) {
        guard let search else { return }
        searching = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let found = (try? await search.search(words, in: nil, limit: Self.matchRows * 4)) ?? []
            guard !Task.isCancelled, let self, self.token?.words == words else { return }
            self.setMatches(
                found.map { Offer(id: $0.row.id, type: $0.row.type, title: RowText.name($0.row)) }.map(self.itemMatch))
        }
    }

    private func itemMatch(_ offer: Offer) -> Match {
        Match(kind: .item(id: offer.id, type: offer.type), title: offer.title, detail: names.label(offer.type))
    }

    private func setMatches(_ rows: [Match]) {
        matches = rows
        matchedWords = token?.words
        chosenMatch = 0
    }

    /// Finishes the chip being typed as a key does, and says whether no chip is left open.
    ///
    /// A reopened chip left as it was goes back as it was. A key never chooses a match found for earlier words, which
    /// still show while the search for the words typed now is under way.
    @discardableResult
    private func finishTypedChip() -> Bool {
        guard let token else { return true }
        if let editing = token.editing, endText == editing.chip.value {
            chips.insert(editing.chip, at: min(editing.index, chips.count))
            finishToken()
            return true
        }
        if matchedWords == token.words { commitChosen() }
        return self.token == nil
    }

    private func commitChosen() {
        guard let token else { return }
        if matches.indices.contains(chosenMatch) {
            let match = matches[chosenMatch]
            commit(match.kind, title: match.title)
            return
        }
        if token.prefix == .property, let field = token.field, !Self.isBlank(endText), Self.typed(field.kind) {
            if case .choice = field.kind { return }
            addChip(.property(name: field.name), label: field.label, value: endText)
            finishToken()
        }
    }

    private func commit(_ kind: Match.Kind, title: String) {
        switch kind {
        case .tag(let name), .newTag(let name):
            addChip(.tag(name), label: Words.quickAddTag, value: name)
        case .item(let id, let itemType):
            if itemType == MarfaTypes.collection && type != MarfaTypes.collection {
                addChip(.collection(id: id), label: Words.quickAddCollection, value: title)
            } else {
                addChip(.parent(id: id), label: Words.quickAddParent, value: title)
            }
        case .field(let field):
            choose(field: field)
            return
        case .choice(let word):
            guard let field = token?.field else { return }
            addChip(.property(name: field.name), label: field.label, value: word)
        }
        finishToken()
    }

    /// Adds a chip where the token was, replacing one it can only have once.
    private func addChip(_ kind: ChipKind, label: String, value: String) {
        var at = token?.editing?.index ?? chips.count
        let replaces: (Chip) -> Bool = { chip in
            switch (chip.kind, kind) {
            case (.parent, .parent): true
            case (.property(let a), .property(let b)): a == b
            default: chip.kind == kind
            }
        }
        if let existing = chips.firstIndex(where: replaces) {
            chips.remove(at: existing)
            if existing < at { at -= 1 }
        }
        chips.insert(Chip(kind: kind, label: label, value: value), at: min(at, chips.count))
    }

    private func finishToken() {
        if token?.separated == true, title.hasSuffix(" ") { setTitle(String(title.dropLast())) }
        token = nil
        setEndText("")
        matches = []
        cursor = .end
        changed()
    }

    // MARK: Keeping what was typed

    private func changed() {
        keepRegistration()
    }

    /// Registers while anything is typed, and lets go once nothing is.
    private func keepRegistration() {
        guard isShown else { return }
        if holdsWords, registration == nil {
            // Held strongly: what was typed must outlive the view until it is added or reported.
            registration = unsaved.register(Words.quickAdd, flush: { await self.flush() })
        } else if !holdsWords, !isAdding, let registration {
            unsaved.unregister(registration)
            self.registration = nil
        }
    }

    /// What a quit, a sign-out or the view going hears: an Add under way is waited for, and anything else typed is not
    /// added, because Quick Add adds only when the person chooses Add.
    private func flush() async -> FlushOutcome {
        if let adding {
            switch await adding.value {
            case .success: return .kept
            case .failure(let error): return .failed(reason: Words.makingProblem(error))
            }
        }
        return holdsWords ? .failed(reason: Words.quickAddNotAdded) : .nothingToSave
    }

    /// What was typed, for the person to copy: the title, each chip, and a chip being typed.
    var typedText: String? {
        var lines: [String] = []
        if !title.isEmpty { lines.append(title) }
        for chip in chips { lines.append("\(chip.label): \(chip.value)") }
        if let token {
            let label = token.field?.label ?? String(token.prefix.rawValue)
            lines.append(token.field == nil ? label + endText : "\(label): \(endText)")
        } else if !endText.isEmpty {
            lines.append(endText)
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private func clear() {
        searching?.cancel()
        setTitle("")
        setEndText("")
        chips = []
        token = nil
        matches = []
        cursor = .title
        failure = nil
        if let registration { unsaved.unregister(registration) }
        registration = nil
    }

    private func readForm() {
        formRead?.cancel()
        let type = type
        formRead = Task { [weak self, maker] in
            do {
                let form = try await maker.form(for: type)
                guard let self, self.type == type else { return }
                self.form = form
                self.failure = nil
            } catch {
                guard let self, self.type == type else { return }
                self.failure = Words.makingProblem(error)
            }
        }
    }

    private func setTitle(_ text: String) {
        settingText = true
        title = text
        settingText = false
    }

    private func setEndText(_ text: String) {
        settingText = true
        endText = text
        settingText = false
    }

    private static func matches(_ text: String, _ words: String) -> Bool {
        let words = words.trimmingCharacters(in: .whitespaces)
        return words.isEmpty || text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether a value of the kind can be typed in a chip: words, a number, an address or a choice.
    private static func typed(_ kind: PropertyKind) -> Bool {
        switch kind {
        case .text, .number, .url, .email, .choice: true
        case .date, .dateTime, .boolean: false
        }
    }
}

/// The type identifiers the shell names itself.
enum MarfaTypes {
    static let note = "core.note"
    static let collection = "core.collection"
}
