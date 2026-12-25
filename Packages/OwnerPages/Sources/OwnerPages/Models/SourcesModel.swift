import Foundation
import Marfa
import Observation

/// The sources that wrote the owner's items, with the name and mark each is shown by.
@MainActor @Observable
final class SourcesModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var sources: [ItemSource] = []
    private(set) var problem: OwnerFailure?
    /// The source whose name the owner is editing, and what they typed.
    ///
    /// A refusal keeps both.
    private(set) var editing: String?
    var nameDraft = ""
    /// The name the source had when the owner started renaming it.
    private var nameBase = ""

    private let context: OwnerContext
    private var slot = DraftSlot()

    init(context: OwnerContext) {
        self.context = context
    }

    func reload() async {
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

    func beginRenaming(_ source: ItemSource) {
        editing = source.code
        nameDraft = source.name
        nameBase = source.name
        problem = nil
    }

    func cancelRenaming() {
        editing = nil
        nameDraft = ""
        nameBase = ""
    }

    /// Whether the owner typed a new name that is not saved.
    ///
    /// A name they left alone follows the Marfa.
    var hasUnsavedDraft: Bool {
        guard editing != nil else { return false }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name != nameBase
    }

    func registerDrafts() { slot.register("Source name", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    func saveDraft() async -> OwnerFailure? {
        guard hasUnsavedDraft else { return nil }
        await rename()
        return editing == nil ? nil : problem
    }

    /// Saves the typed name.
    ///
    /// A refusal keeps the sheet open with the name as typed.
    func rename() async {
        guard let code = editing, hasUnsavedDraft else { return }
        await change(code, name: .set(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)))
        if problem == nil { cancelRenaming() }
    }

    private func change(_ code: String, name: SettingChange<String>? = nil, mark: SettingChange<String>? = nil) async {
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.updateSource(code, name: name, mark: mark, expecting: instance)
        }) {
        case .success(let updated):
            if let index = sources.firstIndex(where: { $0.code == code }) { sources[index] = updated }
        case .failure(let failure):
            problem = failure
        }
    }
}
