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

    private let context: OwnerContext
    private var registration: Any?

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
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    public func beginRenaming(_ source: ItemSource) {
        editing = source.code
        nameDraft = source.name
        problem = nil
    }

    public func cancelRenaming() {
        editing = nil
        nameDraft = ""
    }

    public var hasUnsavedDraft: Bool {
        guard let editing, let source = sources.first(where: { $0.code == editing }) else { return false }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name != source.name
    }

    public func registerDrafts() {
        registration = context.register("Source Name", holder: self)
    }

    public func saveDraft() async -> OwnerFailure? {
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
