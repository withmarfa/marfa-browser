import Foundation
import Marfa
import Observation

/// The sources that wrote the owner's items, with the name and mark each is shown by.
@MainActor @Observable
public final class SourcesModel: OwnerDraftHolding {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var sources: [ItemSource] = []
    public private(set) var problem: OwnerFailure?
    /// The source whose name the owner is editing, and what they typed.
    ///
    /// A refusal keeps both.
    public private(set) var editing: String?
    public var nameDraft = ""
    /// The name the source had when the owner started renaming it.
    private var nameBase = ""

    private let context: OwnerContext
    private var slot = DraftSlot()

    public init(context: OwnerContext) {
        self.context = context
    }

    /// Naming a source that is not the app's own needs `keys.manage`.
    public var canNameAny: Bool { context.allowance(of: .keysManage).isAllowed }

    public func reload() async {
        if sources.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.sources() }) {
        case .success(let read):
            sources = read.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if let editing, nameDraft == nameBase, let current = sources.first(where: { $0.code == editing }) {
                nameDraft = current.name
                nameBase = current.name
            }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    public func beginRenaming(_ source: ItemSource) {
        editing = source.code
        nameDraft = source.name
        nameBase = source.name
        problem = nil
    }

    public func cancelRenaming() {
        editing = nil
        nameDraft = ""
        nameBase = ""
    }

    /// Whether the owner typed a new name that is not saved.
    ///
    /// A name they left alone follows the Marfa.
    public var hasUnsavedDraft: Bool {
        guard editing != nil else { return false }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name != nameBase
    }

    public func registerDrafts() { slot.register("Source name", holder: self, in: context) }

    @discardableResult public func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    public func saveDraft() async -> OwnerFailure? {
        guard hasUnsavedDraft else { return nil }
        await rename()
        return editing == nil ? nil : problem
    }

    /// Saves the typed name.
    ///
    /// A refusal keeps the sheet open with the name as typed.
    public func rename() async {
        guard let code = editing, hasUnsavedDraft else { return }
        await change(code, name: .set(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)))
        if problem == nil { cancelRenaming() }
    }

    public func useDefaultName(_ code: String) async { await change(code, name: .clear) }
    public func choose(mark: String, for code: String) async { await change(code, mark: .set(mark)) }
    public func removeMark(from code: String) async { await change(code, mark: .clear) }

    private func change(_ code: String, name: SettingChange<String>? = nil, mark: SettingChange<String>? = nil) async {
        problem = nil
        switch await context.call({ server throws(MarfaError) in
            try await server.updateSource(code, name: name, mark: mark)
        }) {
        case .success(let updated):
            if let index = sources.firstIndex(where: { $0.code == code }) { sources[index] = updated }
        case .failure(let failure):
            problem = failure
        }
    }
}
