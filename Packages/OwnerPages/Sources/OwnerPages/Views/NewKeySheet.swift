import AuthenticationServices
import BrowserDesign
import MarfaAPI
import SwiftUI

/// The New Key sheet: what the key is called, what it reaches and when it expires, then its value, shown once.
///
/// The value lives only in this sheet's state while it shows, and goes nowhere but the pasteboard on Copy. The sheet
/// closes only by its own buttons, so the value is not lost to a stray click.
struct NewKeySheet: View {
    let surface: OwnerSurface
    @State private var shown: ShownKeyValue?
    @State private var creating = false
    @FocusState private var labelFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var session

    private var keys: KeysModel { surface.models.keys }

    var body: some View {
        Group {
            if let shown {
                ShownKeySheet(shown: shown, done: done)
            } else {
                choosing
            }
        }
        .interactiveDismissDisabled()
        // The value shows only once, so a quit does not take it away.
        .presentationPreventsAppTermination(shown != nil)
        .onDisappear { shown = nil }
    }

    // MARK: Choosing

    private var choosing: some View {
        @Bindable var keys = keys
        return SheetForm(
            Text(Words.keysNewKey.string), message: Text(Words.keysNewKeyMessage.string), width: PartSize.wideDialog
        ) {
            SurfaceGroup {
                SurfaceRow(Text(Words.keysLabel.string)) {
                    BoxedTextField(Text(Words.keysLabel.string), text: $keys.choices.label)
                        .focused($labelFocused)
                        .onSubmit(create)
                        .scaledFrame(width: ControlWidth.text)
                }
                SurfaceRow(Text(Words.keysSource.string), detail: Text(Words.keysSourceDetail.string)) {
                    BoxedTextField(
                        Text(Words.keysSource.string),
                        text: Binding(get: { keys.choices.source }, set: { keys.choices.typedSource = $0 })
                    )
                    .onSubmit(create)
                    .scaledFrame(width: ControlWidth.text)
                }
            }
            SurfaceGroup {
                SurfaceRow(Text(Words.keysItems.string)) {
                    levelPopUp(Words.keysItems, selection: $keys.choices.items)
                }
                SurfaceRow(Text(Words.keysItemTypes.string), detail: Text(Words.keysItemTypesDetail.string)) {
                    PopUp(Text(Words.keysItemTypes.string), selection: $keys.choices.itemType) {
                        Text(Words.keysAllTypes.string).tag(String?.none)
                        ForEach(surface.models.types.rows, id: \.id) { type in
                            Text(verbatim: type.title).tag(String?.some(type.id))
                        }
                    }
                }
                SurfaceRow(Text(Words.keysLinks.string)) {
                    levelPopUp(Words.keysLinks, selection: $keys.choices.links)
                }
                SurfaceRow(Text(Words.keysProfile.string)) {
                    levelPopUp(Words.keysProfile, selection: $keys.choices.profile)
                }
                SurfaceRow(Text(Words.keysOwnerTasks.string), detail: Text(Words.keysOwnerTasksDetail.string)) {
                    PopUp(Text(Words.keysOwnerTasks.string), selection: $keys.choices.ownerTasks) {
                        ForEach(KeyOwnerTasks.offered(grantable: keys.grantablePermissions), id: \.self) { tasks in
                            Text(tasks.words.string).tag(tasks)
                        }
                    }
                }
            }
            SurfaceGroup {
                SurfaceRow(Text(Words.keysExpires.string)) {
                    PopUp(Text(Words.keysExpires.string), selection: $keys.choices.expiry) {
                        ForEach(KeyExpiry.allCases, id: \.self) { expiry in
                            Text(expiry.words.string).tag(expiry)
                        }
                    }
                }
            }
            if keys.ownerKeyRefused {
                RowDetail(Text(Words.keysOwnerKeyNeedsManage.string), tone: .needsYou)
            }
            if keys.problemRow == nil, let problem = keys.problem {
                RowDetail(Text(verbatim: problem.message(keepingDraft: true)), tone: .needsYou)
                if surface.asks.refusal == problem {
                    CommandButton(.standard, action: signInAgain) { Text(Words.actionSignInAgain.string) }
                }
            }
        } foot: {
            // While the key is being made, neither Cancel nor Esc closes the sheet, so its value always reaches it.
            CommandButton(.standard, action: cancel) { Text(Words.actionCancel.string) }
                .keyboardShortcut(.cancelAction)
                .disabled(creating)
            CommandButton(.main, action: create) { Text(Words.keysCreateKey.string) }
                .keyboardShortcut(keys.canCreate ? .defaultAction : nil)
                .disabled(!keys.canCreate || creating)
                .ownerWriteControl(needs: keys.writeNeeds)
        }
        .onAppear { labelFocused = true }
    }

    private func levelPopUp(_ label: Words, selection: Binding<AccessLevel>) -> some View {
        PopUp(Text(label.string), selection: selection) {
            ForEach(KeyNarrowing.levels(upTo: .write), id: \.self) { level in
                Text(verbatim: Words.level(level)).tag(level)
            }
        }
    }

    private func cancel() {
        guard !creating else { return }
        keys.discardChoices()
        dismiss()
    }

    /// Signs in again over the sheet, which keeps its choices, so the owner can then make the same key.
    private func signInAgain() {
        Task {
            let grants = surface.grants
            await surface.signInAgain(using: session)
            if surface.grants != grants { keys.forgetProblem() }
        }
    }

    private func create() {
        guard keys.canCreate, !creating else { return }
        creating = true
        Task {
            shown = await keys.create()
            creating = false
        }
    }

    private func done() {
        shown = nil
        dismiss()
    }
}

/// A new key's value, shown once, with Copy and Done.
struct ShownKeySheet: View {
    let shown: ShownKeyValue
    let done: @MainActor () -> Void
    @State private var copy = KeyCopy(hold: Motion.confirmationHold)

    var body: some View {
        SheetForm(
            Text(Words.keysCreatedTitle.string), message: Text(Words.keysCreatedMessage.string),
            width: PartSize.wideDialog
        ) {
            SurfaceGroup {
                SurfaceRow(Text(verbatim: shown.value).fontDesign(.monospaced)) {
                    CommandButton(.standard, isSmall: true) {
                        copy.copy(shown.value)
                    } label: {
                        if copy.copied {
                            HStack(spacing: Spacing.step6) {
                                SymbolIcon(.check, size: IconSize.smallButton)
                                Text(Words.actionCopied.string)
                            }
                        } else {
                            Text(Words.actionCopy.string)
                        }
                    }
                }
            }
        } foot: {
            CommandButton(.main, action: done) { Text(Words.actionDone.string) }
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// Gives a key less access: each family capped at no more than it holds now, and its owner tasks kept or taken away.
struct KeyLessAccessSheet: View {
    let keys: KeysModel
    let key: APIKey
    @State private var narrowing: KeyNarrowing
    private let held: KeyNarrowing
    @Environment(\.dismiss) private var dismiss

    init(keys: KeysModel, key: APIKey) {
        self.keys = keys
        self.key = key
        held = KeyNarrowing(key: key)
        _narrowing = State(initialValue: KeyNarrowing(key: key))
    }

    var body: some View {
        SheetForm(
            Text(Words.keysLessAccessTitle.string), message: Text(verbatim: Words.keysLessAccessMessage(key.label))
        ) {
            SurfaceGroup {
                SurfaceRow(Text(Words.keysItems.string)) {
                    levelPopUp(Words.keysItems, upTo: held.items, selection: $narrowing.items)
                }
                SurfaceRow(Text(Words.keysLinks.string)) {
                    levelPopUp(Words.keysLinks, upTo: held.links, selection: $narrowing.links)
                }
                SurfaceRow(Text(Words.keysProfile.string)) {
                    levelPopUp(Words.keysProfile, upTo: held.profile, selection: $narrowing.profile)
                }
                if !key.permissions.isEmpty {
                    SurfaceRow(Text(Words.keysOwnerTasks.string)) {
                        PopUp(Text(Words.keysOwnerTasks.string), selection: $narrowing.keepsTasks) {
                            Text(Words.keysTasksKeep.string).tag(true)
                            Text(Words.keysTasksNone.string).tag(false)
                        }
                    }
                }
            }
        } foot: {
            CommandButton(.standard, action: { dismiss() }) { Text(Words.actionCancel.string) }
                .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: narrow) { Text(Words.actionGiveLess.string) }
                .keyboardShortcut(narrowing.takesAway ? .defaultAction : nil)
                .disabled(!narrowing.takesAway)
                .ownerWriteControl(needs: keys.writeNeeds)
        }
    }

    private func levelPopUp(_ label: Words, upTo level: AccessLevel, selection: Binding<AccessLevel>) -> some View {
        PopUp(Text(label.string), selection: selection) {
            ForEach(KeyNarrowing.levels(upTo: level), id: \.self) { level in
                Text(verbatim: Words.level(level)).tag(level)
            }
        }
    }

    private func narrow() {
        let narrowing = narrowing
        dismiss()
        Task { await keys.narrow(narrowing.key, permissions: narrowing.permissions, reach: narrowing.reach) }
    }
}

/// Gives a key a new expiry, counted from now, or none.
struct KeyExpirySheet: View {
    let keys: KeysModel
    let key: APIKey
    @State private var expiry = KeyExpiry.days90
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetForm(Text(Words.keysChangeExpiry.string), message: Text(verbatim: Words.changeExpiryMessage(key.label))) {
            SurfaceGroup {
                SurfaceRow(Text(Words.keysExpires.string)) {
                    PopUp(Text(Words.keysExpires.string), selection: $expiry) {
                        ForEach(KeyExpiry.allCases, id: \.self) { expiry in
                            Text(expiry.words.string).tag(expiry)
                        }
                    }
                }
            }
        } foot: {
            CommandButton(.standard, action: { dismiss() }) { Text(Words.actionCancel.string) }
                .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: change) { Text(Words.actionChange.string) }
                .keyboardShortcut(.defaultAction)
                .ownerWriteControl(needs: keys.writeNeeds)
        }
    }

    private func change() {
        let date = expiry.date(from: .now)
        dismiss()
        Task { await keys.setExpiry(of: key, to: date) }
    }
}

extension KeyOwnerTasks {
    var words: Words {
        switch self {
        case .none: .keysTasksNone
        case .backups: .keysTasksBackups
        case .settings: .keysTasksSettings
        case .webhooks: .keysTasksWebhooks
        case .activity: .keysTasksActivity
        case .all: .keysTasksAll
        }
    }
}

extension KeyExpiry {
    var words: Words {
        switch self {
        case .days30: .keysIn30Days
        case .days90: .keysIn90Days
        case .year: .keysIn1Year
        case .never: .timeNever
        }
    }
}
