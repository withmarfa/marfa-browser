import BrowserCore
import BrowserDesign
import Foundation

/// What a small sheet asks for: one line of text, for one thing to be named or added.
enum NameSheetKind: Hashable, Identifiable {
    /// A tag for the selected items.
    case addTag(count: Int)
    case saveAsView
    case newCollection
    /// A new name for a collection, which starts as the name it has.
    case renameCollection(current: String)
    /// A page Marfa saves as a bookmark.
    case addWebAddress

    var id: Self { self }

    var title: String {
        switch self {
        case .addTag: Words.addTag
        case .saveAsView: DesignWords.saveAsView.string
        case .newCollection: Words.newCollection
        case .renameCollection: Words.renameCollection
        case .addWebAddress: Words.addWebAddress
        }
    }

    var message: String? {
        switch self {
        case .addTag(let count): Words.addTagTitle(count: count)
        case .saveAsView: Words.saveAsViewMessage
        case .addWebAddress: Words.addWebAddressMessage
        case .newCollection, .renameCollection: nil
        }
    }

    var placeholder: String {
        switch self {
        case .addTag: Words.tagName
        case .saveAsView, .newCollection, .renameCollection: Words.name
        case .addWebAddress: Words.webAddress
        }
    }

    /// The words of the main button.
    var mainButton: String {
        switch self {
        case .addTag: Words.addTag
        case .saveAsView: Words.save
        case .newCollection: Words.create
        case .renameCollection: DesignWords.rename.string
        case .addWebAddress: DesignWords.add.string
        }
    }

    /// The text the field holds when the sheet opens.
    var startingText: String {
        if case .renameCollection(let current) = self { current } else { "" }
    }

    /// What the field holds, without the spaces and line breaks around it.
    static func cleaned(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the text is ready to save: there is something in it, and a web address is one.
    func accepts(_ text: String) -> Bool {
        let text = Self.cleaned(text)
        guard !text.isEmpty else { return false }
        return self != .addWebAddress || Self.isWebAddress(text)
    }

    /// Why a line the person has typed cannot be saved yet, or `nil`.
    ///
    /// An empty field has no reason: its button is unavailable.
    func problem(with text: String) -> String? {
        let text = Self.cleaned(text)
        guard self == .addWebAddress, !text.isEmpty, !Self.isWebAddress(text) else { return nil }
        return Words.notAWebAddress
    }

    private static func isWebAddress(_ text: String) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return false }
        return url.host()?.isEmpty == false
    }
}

/// A small sheet's text, from the moment it opens to the moment it saves or is cancelled.
///
/// The text is a Marfa write that has not been made, so the sheet registers with ``UnsavedText`` while it is open: a
/// quit, a window close or a sign-out saves it first, and stops if it cannot. Cancelling keeps nothing. A save that
/// fails leaves the sheet open with what was typed and why it failed.
@MainActor
@Observable
final class NameSheetModel {
    let kind: NameSheetKind
    var text: String
    /// Why the last save failed, in words to show.
    private(set) var failure: String?
    private(set) var isSaving = false

    /// Saves the cleaned text, and gives the reason when it could not.
    @ObservationIgnored private let save: @MainActor (String) async -> String?
    @ObservationIgnored private let close: @MainActor () -> Void
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private var registration: UnsavedText.Registration?

    init(
        _ kind: NameSheetKind, unsaved: UnsavedText, save: @escaping @MainActor (String) async -> String?,
        close: @escaping @MainActor () -> Void
    ) {
        self.kind = kind
        self.unsaved = unsaved
        self.save = save
        self.close = close
        text = kind.startingText
    }

    /// Whether the main button is available.
    var canSubmit: Bool { kind.accepts(text) && !isSaving }

    /// What to say under the field: why the last save failed, or why the text cannot be saved.
    var message: String? { failure ?? kind.problem(with: text) }

    /// Adds the sheet to the list of text fields that write Marfa data.
    ///
    /// It does nothing while the sheet is on the list.
    func appear() {
        guard registration == nil else { return }
        registration = unsaved.register(kind.title) { [weak self] in await self?.flush() ?? .nothingToSave }
    }

    /// Takes the sheet off the list.
    func disappear() {
        if let registration { unsaved.unregister(registration) }
        registration = nil
    }

    /// Saves, and closes the sheet when it is saved.
    func submit() async {
        guard canSubmit else { return }
        if let reason = await write(NameSheetKind.cleaned(text)) { failure = reason } else { finish() }
    }

    /// Closes the sheet and keeps nothing.
    func cancel() {
        text = ""
        failure = nil
        finish()
    }

    /// Saves what the field holds because the app is about to quit, close the window or sign out.
    private func flush() async -> FlushOutcome {
        guard !NameSheetKind.cleaned(text).isEmpty else { return .nothingToSave }
        if let problem = kind.problem(with: text) { return .failed(reason: problem) }
        if isSaving { return .kept }
        if let reason = await write(NameSheetKind.cleaned(text)) { return .failed(reason: reason) }
        finish()
        return .kept
    }

    private func write(_ cleaned: String) async -> String? {
        isSaving = true
        failure = nil
        defer { isSaving = false }
        return await save(cleaned)
    }

    private func finish() {
        text = ""
        disappear()
        close()
    }
}
