import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Observation

/// Where the types come from.
///
/// The app answers it from the working copy's catalog, which reads the Marfa's types with their revisions and where each
/// came from.
public protocol OwnerTypeSource: Sendable {
    /// The Marfa's item types, read from it now.
    func itemTypes() async throws -> [ItemType]
}

/// Where a type's whole definition is read before one change is made to it.
///
/// A replacement sends the whole definition, so a change must start from everything the Marfa holds for the type. The
/// package has no typed call that reads it yet, so the app lends none and the page offers no change to a definition until it
/// does (marfa-swift issue "Read one item type's whole definition for an owner app").
public protocol TypeDefinitionSource: Sendable {
    func definition(of id: String) async throws -> Components.Schemas.TypeDefinitionUpdate
}

/// Where a type sits on the page.
public enum TypeGroup: String, Hashable, Sendable, CaseIterable {
    /// The owner's own, `user.*`.
    case yours
    /// Made by an app or a key.
    case fromApps
    /// Installed with a plugin.
    case fromPlugins
    /// Shipped with Marfa.
    case builtIn
}

/// One row of the type list.
public struct TypeRow: Hashable, Sendable, Identifiable {
    public let type: ItemType
    public let group: TypeGroup
    /// How many items the Marfa holds of the type, or `nil` where the credential may not read the count.
    public let count: Int?
    /// The types that are based on this one.
    public let children: [String]

    public var id: String { type.id }
    /// What the type is called to the owner.
    public var title: String { type.label ?? type.id }

    /// Whether the owner may delete the type: one that is theirs or an app's, that no type is based on and that holds no item.
    public var isDeletable: Bool {
        switch group {
        case .yours, .fromApps: children.isEmpty && (count ?? 0) == 0
        case .fromPlugins, .builtIn: false
        }
    }
}

/// A change to one type's definition.
public enum TypeEdit: Hashable, Sendable {
    case label(String)
    case plural(String)
    case description(String)
    /// An empty text takes the guidance away.
    case guidance(String)
    /// How many whole days a feed item stays; `nil` keeps them.
    case feedDays(Int?)
    case addField(NewTypeField)
    case removeField(String)
    /// The words of the type's status field, each in one of the four groups.
    case statusWords(field: String, [NewStatusWord])
    case changeField(String, FieldChange)
}

public struct NewTypeField: Hashable, Sendable {
    public var name: String
    public var label: String
    /// The Marfa's name for the field's kind, such as `string`, `integer` or `enum`.
    public var kind: String
    public var choices: [String]
    public var isRequired: Bool
    public var isSearchable: Bool

    public init(
        name: String, label: String, kind: String, choices: [String] = [], isRequired: Bool = false,
        isSearchable: Bool = true
    ) {
        self.name = name
        self.label = label
        self.kind = kind
        self.choices = choices
        self.isRequired = isRequired
        self.isSearchable = isSearchable
    }
}

public struct FieldChange: Hashable, Sendable {
    public var label: String?
    public var description: String?
    public var isSearchable: Bool?
    public var maxLength: Int?

    public init(label: String? = nil, description: String? = nil, isSearchable: Bool? = nil, maxLength: Int? = nil) {
        self.label = label
        self.description = description
        self.isSearchable = isSearchable
        self.maxLength = maxLength
    }
}

public struct NewStatusWord: Hashable, Sendable {
    public var value: String
    public var group: StatusGroup
    public var meaning: String?

    public init(value: String, group: StatusGroup, meaning: String? = nil) {
        self.value = value
        self.group = group
        self.meaning = meaning
    }
}

/// A type the owner makes, under `user.`.
public struct NewType: Hashable, Sendable {
    /// What follows `user.`, lower case with letters, digits and dots.
    public var name: String
    public var label: String
    /// Empty leaves it to the Marfa, which makes one from the label.
    public var plural: String
    public var icon: String?
    /// The type this one is based on; `nil` bases it on nothing.
    public var parent: String?

    public init(name: String, label: String, plural: String = "", icon: String? = nil, parent: String? = nil) {
        self.name = name
        self.label = label
        self.plural = plural
        self.icon = icon
        self.parent = parent
    }

    public var id: String { "user.\(name)" }
}

/// What the owner types about one type, kept until it is saved.
public struct TypeTextDraft: Hashable, Sendable {
    public var label: String
    public var plural: String
    public var description: String

    init(_ type: ItemType) {
        label = type.label ?? ""
        plural = type.plural
        description = type.description ?? ""
    }
}

/// What the Marfa holds for a type that changed while the owner was changing it.
public struct TypeConflict: Hashable, Sendable {
    public let current: ItemType?
    public let revision: String?
}

/// The types of the Marfa: the list with counts and where each came from, one type's words, fields, icon and feed window,
/// and making and deleting a type.
///
/// A change sends the revision the page read. If another sign-in changed the type meanwhile the Marfa refuses, nothing is
/// written, the owner's draft stays and ``conflicts`` holds what the Marfa holds now.
@MainActor @Observable
public final class TypesModel: OwnerDraftHolding {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var rows: [TypeRow] = []
    public private(set) var problem: OwnerFailure?
    /// Why the last change to one type was not made, by the type.
    public private(set) var problems: [String: OwnerFailure] = [:]
    public private(set) var conflicts: [String: TypeConflict] = [:]
    public var drafts: [String: TypeTextDraft] = [:]
    public private(set) var isWorking = false

    private let context: OwnerContext
    private let source: any OwnerTypeSource
    private let definitions: (any TypeDefinitionSource)?
    private var registration: Any?

    /// The prefix of the types an app keeps for itself, which the page leaves off the list. `system.*` is machinery and is always
    /// left off.
    private let ownVendor: String?

    public init(
        context: OwnerContext, source: any OwnerTypeSource, definitions: (any TypeDefinitionSource)? = nil,
        ownVendor: String? = nil
    ) {
        self.context = context
        self.source = source
        self.definitions = definitions
        self.ownVendor = ownVendor
    }

    public var allowance: OwnerAllowance { context.allowance(of: .schemaWrite) }
    public var canChange: Bool { allowance.isAllowed }
    /// Whether a definition can be changed from here.
    ///
    /// The package has no call yet that reads the whole definition.
    public var canChangeDefinitions: Bool { canChange && definitions != nil }

    public func rows(in group: TypeGroup) -> [TypeRow] { rows.filter { $0.group == group } }
    public func row(_ id: String) -> TypeRow? { rows.first { $0.id == id } }

    /// What cannot change about a type, in the owner's words, or `nil` where all of it can.
    public func fixedLine(of row: TypeRow) -> String? {
        switch row.group {
        case .yours: nil
        case .fromApps:
            String(localized: "An app made this type. Its fields change when the app does.", bundle: .module)
        case .fromPlugins:
            String(
                localized:
                    "A plugin installed this type, so it changes only with the plugin. You can still choose its icon.",
                bundle: .module)
        case .builtIn:
            String(
                localized: "Marfa ships this type. You can choose its icon and make a type based on it.",
                bundle: .module)
        }
    }

    public func reload() async {
        if rows.isEmpty { load = .loading }
        let result = await context.callAny { _ in try await source.itemTypes() }
        guard case .success(let types) = result else {
            if case .failure(let failure) = result { load = .failed(failure) }
            return
        }
        var counts: [String: Int] = [:]
        if case .success(let overview) = await context.call({ server throws(MarfaError) in try await server.overview() }
        ) {
            counts = Dictionary(overview.types.map { ($0.id, $0.count) }, uniquingKeysWith: { first, _ in first })
        }
        let shown = types.filter { !Self.isHidden($0.id, ownVendor: ownVendor) }
        let children = Dictionary(grouping: shown.compactMap { type in type.parent.map { ($0, type.id) } }, by: \.0)
            .mapValues { $0.map(\.1) }
        rows = shown.map { type in
            TypeRow(type: type, group: Self.group(of: type), count: counts[type.id], children: children[type.id] ?? [])
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        load = .loaded
    }

    static func isHidden(_ id: String, ownVendor: String?) -> Bool {
        if id.hasPrefix("system.") { return true }
        guard let ownVendor, !ownVendor.isEmpty else { return false }
        return id == ownVendor || id.hasPrefix(ownVendor + ".")
    }

    static func group(of type: ItemType) -> TypeGroup {
        switch type.origin {
        case .plugin: .fromPlugins
        case .platform: .builtIn
        case .registered, .unknown: type.id.hasPrefix("user.") ? .yours : .fromApps
        }
    }

    // MARK: Words

    /// The owner's words for a type, started from what the Marfa holds.
    public func draft(for id: String) -> TypeTextDraft? {
        if let draft = drafts[id] { return draft }
        guard let row = row(id) else { return nil }
        let draft = TypeTextDraft(row.type)
        drafts[id] = draft
        return draft
    }

    public var hasUnsavedDraft: Bool {
        drafts.contains { id, draft in row(id).map { TypeTextDraft($0.type) != draft } ?? false }
    }

    public func registerDrafts() {
        registration = context.register("Type words", holder: self)
    }

    /// Saves every changed word of every type.
    ///
    /// The drafts of a refused save stay as typed.
    public func saveDraft() async -> OwnerFailure? {
        var first: OwnerFailure?
        for id in drafts.keys.sorted() {
            if let failure = await saveWords(of: id), first == nil { first = failure }
        }
        return first
    }

    /// Saves the label, plural and description the owner typed for `id`, each only where it differs from the Marfa's.
    @discardableResult
    public func saveWords(of id: String) async -> OwnerFailure? {
        guard let row = row(id), let draft = drafts[id] else { return nil }
        let held = TypeTextDraft(row.type)
        var edits: [TypeEdit] = []
        if draft.label != held.label { edits.append(.label(draft.label)) }
        if draft.plural != held.plural { edits.append(.plural(draft.plural)) }
        if draft.description != held.description { edits.append(.description(draft.description)) }
        guard !edits.isEmpty else { return nil }
        return await change(id, edits)
    }

    /// Takes the Marfa's current type in place of the owner's draft, after a conflict.
    public func useCurrent(_ id: String) {
        guard let current = conflicts[id]?.current else { return }
        drafts[id] = TypeTextDraft(current)
        conflicts[id] = nil
        problems[id] = nil
    }

    public func discardDraft(_ id: String) {
        drafts[id] = nil
        problems[id] = nil
    }

    // MARK: Changing one type

    /// Makes `edits` to the type `id`.
    ///
    /// The whole definition is read first, the edits are made on it, the Marfa checks it, and only then is it sent with
    /// the revision the page read. It answers why it was not saved, or `nil`.
    @discardableResult
    public func change(_ id: String, _ edits: [TypeEdit]) async -> OwnerFailure? {
        guard let row = row(id) else { return .notFound }
        guard canChange else { return fail(id, .notPermitted(InstancePermission.schemaWrite.rawValue)) }
        guard let definitions else {
            return fail(
                id, .failed(String(localized: "This app cannot change a type’s definition yet.", bundle: .module)))
        }
        guard row.group == .yours || row.group == .fromApps else {
            return fail(id, .failed(fixedLine(of: row) ?? ""))
        }
        isWorking = true
        defer { isWorking = false }
        problems[id] = nil
        let sent: Components.Schemas.TypeDefinitionUpdate
        do {
            let held = try await definitions.definition(of: id)
            sent = try Self.apply(edits, to: held, revision: row.type.revision)
        } catch let error as MarfaError {
            return fail(id, OwnerFailure(error))
        } catch {
            return fail(id, .rejected(String(localized: "The change could not be made to this type.", bundle: .module)))
        }
        let checked = sent
        let client = Client(context.server)
        if let input = try? Self.input(from: checked) {
            let result = await context.callAny { _ in _ = try await client.check(itemType: input) }
            if case .failure(let failure) = result { return fail(id, failure) }
        }
        let result = await context.callAny { _ in _ = try await client.replace(itemType: id, with: checked) }
        switch result {
        case .success:
            conflicts[id] = nil
            drafts[id] = nil
            await reload()
            return nil
        case .failure(let failure):
            if failure.isConflict { await readConflict(id) }
            await context.askForMore(failure)
            return fail(id, failure)
        }
    }

    private func fail(_ id: String, _ failure: OwnerFailure) -> OwnerFailure {
        problems[id] = failure
        problem = failure
        return failure
    }

    private func readConflict(_ id: String) async {
        let result = await context.callAny { _ in try await source.itemTypes() }
        guard case .success(let types) = result else { return }
        let current = types.first { $0.id == id }
        conflicts[id] = TypeConflict(current: current, revision: current?.revision)
    }

    // MARK: Icon

    /// Sets the owner's icon for any type, or with `nil` takes it away so the maker's shows again.
    @discardableResult
    public func setIcon(_ icon: String?, of id: String) async -> OwnerFailure? {
        guard canChange else { return fail(id, .notPermitted(InstancePermission.schemaWrite.rawValue)) }
        isWorking = true
        defer { isWorking = false }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.setTypeIcon(icon, ofType: id, expecting: instance)
        }) {
        case .success:
            problems[id] = nil
            await reload()
            return nil
        case .failure(let failure):
            await context.askForMore(failure)
            return fail(id, failure)
        }
    }

    // MARK: Making and deleting

    /// Makes a type of the owner's.
    ///
    /// The Marfa checks it first, and a refusal keeps what the owner typed.
    @discardableResult
    public func make(_ new: NewType) async -> OwnerFailure? {
        guard canChange else { return fail(new.id, .notPermitted(InstancePermission.schemaWrite.rawValue)) }
        isWorking = true
        defer { isWorking = false }
        problem = nil
        let definition: Components.Schemas.TypeDefinitionInput
        do {
            definition = try Self.definition(of: new)
        } catch {
            return fail(
                new.id,
                .rejected(
                    String(localized: "The type’s name can use lower case letters, digits and dots.", bundle: .module)))
        }
        let client = Client(context.server)
        let checked = await context.callAny { _ in _ = try await client.check(itemType: definition) }
        if case .failure(let failure) = checked { return fail(new.id, failure) }
        let result = await context.callAny { _ in _ = try await client.register(itemType: definition) }
        switch result {
        case .success:
            await reload()
            return nil
        case .failure(let failure):
            await context.askForMore(failure)
            return fail(new.id, failure)
        }
    }

    /// Deletes a type no item, type or setting uses. `force` is for a type the Marfa says is in use, after the owner agreed to
    /// leave the items and settings naming it as they are.
    @discardableResult
    public func delete(_ id: String, force: Bool = false) async -> OwnerFailure? {
        guard let row = row(id) else { return .notFound }
        guard canChange else { return fail(id, .notPermitted(InstancePermission.schemaWrite.rawValue)) }
        guard row.group == .yours || row.group == .fromApps else { return fail(id, .failed(fixedLine(of: row) ?? "")) }
        isWorking = true
        defer { isWorking = false }
        let client = Client(context.server)
        let revision = row.type.revision
        let result = await context.callAny { _ in
            try await client.delete(itemType: id, force: force, revision: revision)
        }
        switch result {
        case .success:
            problems[id] = nil
            await reload()
            return nil
        case .failure(let failure):
            if failure.isConflict { await readConflict(id) }
            await context.askForMore(failure)
            return fail(id, failure)
        }
    }
}
