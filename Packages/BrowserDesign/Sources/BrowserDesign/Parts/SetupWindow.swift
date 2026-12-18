import SwiftUI

/// The words at the foot of the setup window: a quiet sentence, and the words that act, such as "Don’t have a Marfa?
/// Set One Up" or "Back".
public struct SetupLastLine {
    let text: Text?
    let link: Text
    let isCancel: Bool
    let isEnabled: Bool
    let action: @MainActor () -> Void

    /// - Parameters:
    ///   - text: The sentence before the link, if there is one.
    ///   - link: The words that act.
    ///   - isCancel: Whether the link is the step's Cancel or Back, which Escape chooses.
    ///   - isEnabled: Whether the link acts now; a dimmed link does nothing.
    ///   - action: What the link does.
    public init(
        _ text: Text? = nil, link: Text, isCancel: Bool = false, isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.text = text
        self.link = link
        self.isCancel = isCancel
        self.isEnabled = isEnabled
        self.action = action
    }
}

/// The window for signing in and setting up a Marfa: one column with the Marfa mark, a title, a sentence, the slot
/// (what the step asks for or shows), a line under it, the buttons and a last line.
///
/// Every step is the same size, ``PartSize/setupWindow`` by ``PartSize/setupWindowHeight`` at the text size, unless its
/// words need more height, such as a long refusal, when the window grows to hold them. It is no taller than
/// ``EnvironmentValues/setupWindowRoom``, where the step's words and slot scroll. The mark, the title and
/// the sentence keep their places at the top; the buttons and the last line are pinned at the foot, so the main button is
/// in one place on every step and nothing moves when a refusal shows. A step that asks for something (`asks`) keeps
/// the line under the slot even when it is empty. A change of step cross-fades the title, the sentence and the slot,
/// with no movement, and so does a refusal; Reduce Motion keeps the fades. VoiceOver reads a refusal when it shows.
public struct SetupWindow<Slot: View, Actions: View>: View {
    private let title: Text
    private let say: Text?
    private let step: AnyHashable
    private let asks: Bool
    private let under: String?
    private let isRefusal: Bool
    private let isDone: Bool
    private let last: SetupLastLine?
    private let slot: Slot
    private let actions: Actions
    @Environment(\.interfaceTextSize) private var textSize
    @Environment(\.setupWindowRoom) private var room
    @State private var headHeight: CGFloat = 0
    @State private var footHeight: CGFloat = 0

    /// Creates the window's content.
    ///
    /// - Parameters:
    ///   - title: What this step is.
    ///   - say: One or two sentences under the title.
    ///   - step: Which step this is: a change of it cross-fades the step's words and slot.
    ///   - asks: Whether the step asks for something, so it keeps room for a refusal.
    ///   - under: The line under the slot: a refusal, or a note.
    ///   - isRefusal: Whether `under` asks the person to change something; drawn in red.
    ///   - isDone: Whether the Marfa is ready, which draws a tick on the mark once.
    ///   - last: The last line, if the step has one.
    ///   - slot: What the step asks for or shows.
    ///   - actions: The step's commands, the main one last, each a ``CommandButton`` whose `minimumWidth` is
    ///     ``PartSize/setupCommand``.
    public init(
        title: Text, say: Text? = nil, step: AnyHashable, asks: Bool = false, under: String? = nil,
        isRefusal: Bool = false, isDone: Bool = false, last: SetupLastLine? = nil, @ViewBuilder slot: () -> Slot,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.say = say
        self.step = step
        self.asks = asks
        self.under = under
        self.isRefusal = isRefusal
        self.isDone = isDone
        self.last = last
        self.slot = slot()
        self.actions = actions()
    }

    public var body: some View {
        VStack(spacing: 0) {
            // The step's words and slot scroll only when the window cannot grow to hold them, so the buttons stay in
            // the window.
            ScrollView(.vertical) {
                head
                    .padding(.bottom, Spacing.step16)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { headHeight = $0 })
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 0) {
                HStack(spacing: Spacing.step8) { actions }
                    .scaledFrame(width: PartSize.setupColumn)
                ZStack {
                    if let last { LastLine(last: last) }
                }
                .scaledFrame(height: PartSize.setupLastLine)
                .padding(.top, Spacing.step16)
            }
            .padding(.bottom, PartSize.setupFoot)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { footHeight = $0 })
        }
        .scaledFrame(width: PartSize.setupWindow)
        .frame(height: height, alignment: .top)
        .background(DesignColor.sheet)
        .animation(.easeInOut(duration: Motion.duration), value: step)
        .animation(.easeInOut(duration: Motion.duration), value: under)
    }

    /// The window's height: the design's, at the text size, or more when the step's words need more, such as a long
    /// refusal, but never more than ``EnvironmentValues/setupWindowRoom``.
    private var height: CGFloat {
        let design = TextScale.points(PartSize.setupWindowHeight, textSize: textSize)
        return min(max(design, headHeight + footHeight), room ?? .infinity)
    }

    private var head: some View {
        VStack(spacing: 0) {
            SetupMark(isDone: isDone)
                .padding(.top, PartSize.setupTop)
                .padding(.bottom, Spacing.step16)
            VStack(spacing: 0) {
                title.textStyle(.title1).foregroundStyle(DesignColor.text)
                if let say {
                    say.textStyle(.body).foregroundStyle(DesignColor.textSecondary)
                        .padding(.top, Spacing.step6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                slot.padding(.top, Spacing.step24)
                if asks || under != nil {
                    UnderLine(words: under, isRefusal: isRefusal)
                }
            }
            .id(step)
            .transition(.opacity)
            .multilineTextAlignment(.center)
        }
        .scaledFrame(width: PartSize.setupColumn)
        .frame(maxWidth: .infinity)
    }
}

extension EnvironmentValues {
    /// The most height the setup window may take, such as the height its screen gives, or `nil` for no limit.
    @Entry public var setupWindowRoom: CGFloat? = nil
}

/// The line under the setup window's slot, set left: a refusal, or a note in the secondary color.
private struct UnderLine: View {
    let words: String?
    let isRefusal: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let words {
                Text(verbatim: words)
                    .textStyle(.callout)
                    .foregroundStyle(isRefusal ? DesignColor.destructive : DesignColor.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Spacing.tight)
        .scaledFrame(minHeight: PartSize.setupUnder, alignment: .topLeading)
        .padding(.top, Spacing.step8)
        .onChange(of: words, initial: true) { _, words in
            if let words { AccessibilityNotification.Announcement(words).post() }
        }
    }
}

private struct LastLine: View {
    let last: SetupLastLine

    var body: some View {
        HStack(spacing: Spacing.step6) {
            if let text = last.text {
                text.foregroundStyle(DesignColor.textSecondary)
            }
            Button(action: last.action) { last.link }
                .buttonStyle(.plain)
                .foregroundStyle(.accentText)
                .keyboardShortcut(last.isCancel ? .cancelAction : nil)
                .disabled(!last.isEnabled)
        }
        .textStyle(.callout)
        .scaledFrame(height: PartSize.setupLastLine)
    }
}

/// The Marfa mark at the top of the setup window, with a tick in the done color once a Marfa is ready, drawn on once.
private struct SetupMark: View {
    let isDone: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceTextSize) private var textSize

    var body: some View {
        MarfaMark(height: PartSize.setupMark)
            .scaledFrame(width: PartSize.setupMark, height: PartSize.setupMark)
            .overlay(alignment: .bottomTrailing) {
                if isDone {
                    Image(symbol: .check)
                        .font(
                            .system(
                                size: TextScale.points(
                                    SymbolIcon.fontSize(forIconSize: PartSize.icon), textSize: textSize),
                                weight: .bold)
                        )
                        .foregroundStyle(DesignColor.onAccent)
                        .scaledFrame(width: PartSize.setupMarkTick, height: PartSize.setupMarkTick)
                        .background(DesignColor.done, in: .circle)
                        .overlay(Circle().strokeBorder(DesignColor.sheet, lineWidth: Spacing.tight))
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.symbolEffect(.drawOn)))
                        // The step's title says the Marfa is ready.
                        .accessibilityHidden(true)
                }
            }
            .animation(.easeInOut(duration: Motion.duration), value: isDone)
    }
}

/// A field with its label inside the box, as Marfa's own pages draw it: empty and at rest, the label fills the field;
/// focused or filled, the label sits small at the top with the value under it.
///
/// It has the keyboard when it appears. Focused, it shows the accent edge and halo; refused, a red edge and label,
/// which clear when the text changes.
public struct LabelField: View {
    /// In from the box's edge to its words.
    private static let inset: CGFloat = 14
    /// The halo round the box while it has the keyboard.
    private static let halo: CGFloat = 4
    private let label: Text
    private let text: Binding<String>
    private let isRefused: Bool
    private let onSubmit: @MainActor () -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled

    /// Creates the field.
    ///
    /// - Parameters:
    ///   - label: What the field asks for, such as "Address".
    ///   - text: The text typed.
    ///   - isRefused: Whether the text was refused, so the person must change it.
    ///   - onSubmit: What Return does.
    public init(
        _ label: Text, text: Binding<String>, isRefused: Bool = false,
        onSubmit: @escaping @MainActor () -> Void = {}
    ) {
        self.label = label
        self.text = text
        self.isRefused = isRefused
        self.onSubmit = onSubmit
    }

    public var body: some View {
        let isUp = isFocused || !text.wrappedValue.isEmpty
        ZStack(alignment: .leading) {
            label
                .textStyle(isUp ? .callout : .title3)
                .fontWeight(.regular)
                .foregroundStyle(isRefused ? DesignColor.destructive : DesignColor.textSecondary)
                .frame(maxHeight: .infinity, alignment: isUp ? .top : .center)
                .padding(.top, isUp ? Spacing.step6 : 0)
                .accessibilityHidden(true)
            TextField(text: text, prompt: Text(verbatim: "")) { label }
                .textFieldStyle(.plain)
                .textStyle(.title3)
                .fontWeight(.regular)
                .foregroundStyle(DesignColor.text)
                .labelsHidden()
                .accessibilityLabel(label)
                .autocorrectionDisabled()
                .textContentType(.URL)
                .focused($isFocused)
                .onSubmit(onSubmit)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, Spacing.step8)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, Self.inset)
        .scaledFrame(height: PartSize.labelField)
        .background(DesignColor.raised, in: .rect(cornerRadius: Radius.surface))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.surface)
                .strokeBorder(edge, lineWidth: Spacing.hairline)
        }
        .background {
            if isFocused && !isRefused {
                RoundedRectangle(cornerRadius: Radius.surface + Self.halo)
                    .fill(.accentTint)
                    .padding(-Self.halo)
            }
        }
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onAppear { isFocused = true }
        // Shown by a change of step, the field can't take the keyboard while the step before still holds it, until
        // that step's fade ends.
        .task {
            try? await Task.sleep(for: .seconds(Motion.duration))
            if !isFocused && isEnabled { isFocused = true }
        }
        // A disabled field gives up the keyboard, so it takes it back when it can be typed in again.
        .onChange(of: isEnabled) { _, isEnabled in
            if isEnabled { isFocused = true }
        }
    }

    private var edge: AnyShapeStyle {
        if isRefused { return AnyShapeStyle(DesignColor.destructive) }
        return isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(DesignColor.lineStrong)
    }
}

/// Waiting on something outside the window, such as a page in the browser: a small spinner and a few words, in the
/// place a field takes.
public struct WaitLine: View {
    private let words: Text

    public init(_ words: Text) {
        self.words = words
    }

    public var body: some View {
        HStack(spacing: Spacing.related) {
            ProgressView().controlSize(.small)
            words.textStyle(.body).foregroundStyle(DesignColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .scaledFrame(height: PartSize.labelField)
        .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.surface))
        .accessibilityElement(children: .combine)
    }
}

/// Where one of the steps the app takes for the person stands.
public enum StepState: Sendable, Hashable {
    /// Still to come: a grey dot, the words in the tertiary color.
    case waiting
    /// Under way: a small spinner.
    case underWay
    /// Done: a tick in the done color, drawn on as the step finishes.
    case done
    /// Stopped: a warning in orange. The window's title and sentence say why.
    case stopped
}

/// One of the steps the app takes for the person.
public struct StepItem: Identifiable {
    public let id: Int
    let label: Text
    let state: StepState
    let detail: Text?

    /// - Parameters:
    ///   - id: The step's place in the list.
    ///   - label: What the step does, such as "Download Marfa".
    ///   - state: Where it stands.
    ///   - detail: A second line, such as the first line of why it stopped.
    public init(_ id: Int, _ label: Text, state: StepState, detail: Text? = nil) {
        self.id = id
        self.label = label
        self.state = state
        self.detail = detail
    }
}

/// Steps the app takes for the person, in order, in one hairline group: each done, under way, still to come or stopped.
public struct Steps: View {
    private let items: [StepItem]

    public init(_ items: [StepItem]) {
        self.items = items
    }

    public var body: some View {
        SurfaceGroup {
            ForEach(items) { item in
                StepRow(item: item)
            }
        }
    }
}

private struct StepRow: View {
    let item: StepItem
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.related) {
            ZStack {
                switch item.state {
                case .waiting:
                    Circle().fill(DesignColor.textTertiary).frame(width: PartSize.stepDot)
                case .underWay:
                    ProgressView().controlSize(.small)
                case .done:
                    SymbolIcon(.check, size: PartSize.smallIcon)
                        .foregroundStyle(DesignColor.done)
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.symbolEffect(.drawOn)))
                case .stopped:
                    SymbolIcon(.warning, size: PartSize.smallIcon).foregroundStyle(DesignColor.needsYou)
                }
            }
            .scaledFrame(width: PartSize.smallIcon)
            .scaledFrame(height: TextStyle.body.linePoints)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.tight) {
                // VoiceOver reads the step and where it stands, then why it stopped.
                item.label
                    .textStyle(.body)
                    .foregroundStyle(item.state == .waiting ? DesignColor.textTertiary : DesignColor.text)
                    .accessibilityValue(Text(stateWords))
                if let detail = item.detail {
                    detail.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.step8)
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(minHeight: RowHeight.list)
        .animation(.easeInOut(duration: Motion.duration), value: item.state)
    }

    private var stateWords: Words {
        switch item.state {
        case .waiting: .stepWaiting
        case .underWay: .stepUnderWay
        case .done: .stepDone
        case .stopped: .stepStopped
        }
    }
}

/// A command's words that give way to a small spinner, at the same width, once a wait passes
/// ``LoadingSpinner/delay``.
public struct WaitingLabel: View {
    private let words: Text
    private let isWaiting: Bool
    @State private var showsSpinner = false

    /// - Parameters:
    ///   - words: The command's words.
    ///   - isWaiting: Whether the command's work is under way.
    public init(_ words: Text, isWaiting: Bool) {
        self.words = words
        self.isWaiting = isWaiting
    }

    public var body: some View {
        words
            .opacity(showsSpinner ? 0 : 1)
            .overlay {
                // Drawn light, as the words on the accent are: in that tint, and in the dark appearance.
                if showsSpinner {
                    ProgressView().controlSize(.small).tint(DesignColor.onAccent).environment(\.colorScheme, .dark)
                }
            }
            .task(id: isWaiting) {
                guard isWaiting else {
                    showsSpinner = false
                    return
                }
                if await LoadingSpinner.waitsOut(LoadingSpinner.delay) { showsSpinner = true }
            }
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct SetupWindowGallery: View {
    @State private var address = "mira.marfa.so"
    @State private var empty = ""

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step24) {
            SetupWindow(
                title: Text(verbatim: "Sign in to Marfa"),
                say: Text(verbatim: "Enter your Marfa’s address. Your browser opens for you to allow Marfa Browser."),
                step: 1, asks: true, under: "Marfa Browser can’t find a Marfa at this address.", isRefusal: true,
                last: SetupLastLine(Text(verbatim: "Don’t have a Marfa?"), link: Text(verbatim: "Set One Up")) {}
            ) {
                LabelField(Text(verbatim: "Address"), text: $address, isRefused: true)
            } actions: {
                CommandButton(.main, minimumWidth: PartSize.setupCommand, action: nothing) {
                    WaitingLabel(Text(verbatim: "Continue"), isWaiting: false)
                }
            }
            SetupWindow(
                title: Text(verbatim: "Installing Marfa"),
                say: Text(verbatim: "Keep this window open until it finishes."),
                step: 2
            ) {
                Steps([
                    StepItem(0, Text(verbatim: "Download Marfa"), state: .done),
                    StepItem(1, Text(verbatim: "Install it"), state: .underWay),
                    StepItem(2, Text(verbatim: "Start it"), state: .waiting),
                ])
            } actions: {
                CommandButton(.standard, minimumWidth: PartSize.setupCommand, action: nothing) {
                    Text(verbatim: "Cancel")
                }
            }
            SetupWindow(
                title: Text(verbatim: "Choose the owner"),
                say: Text(
                    verbatim: "Choose a username and password on the page that opened, then allow Marfa Browser."),
                step: 3, isDone: true,
                last: SetupLastLine(link: Text(verbatim: "Cancel"), isCancel: true) {}
            ) {
                WaitLine(Text(verbatim: "Waiting for you to finish"))
            } actions: {
                CommandButton(.standard, minimumWidth: PartSize.setupCommand, action: nothing) {
                    Text(verbatim: "Open Page Again")
                }
            }
            VStack(spacing: Spacing.step24) {
                Steps([
                    StepItem(0, Text(verbatim: "Install it"), state: .done),
                    StepItem(
                        1, Text(verbatim: "Start it"), state: .stopped, detail: Text(verbatim: "port 8613 is in use")),
                ])
                LabelField(Text(verbatim: "Address"), text: $empty)
                SurfaceGroup {
                    SurfaceRow(
                        Text(verbatim: "Its files"), detail: Text(verbatim: "In marfa-server, in your home folder."))
                    ChoiceRow(
                        Text(verbatim: "On this Mac"), detail: Text(verbatim: "Install Marfa here, for this Mac only."),
                        minHeight: PartSize.setupChoice, action: nothing)
                }
            }
            .scaledFrame(width: PartSize.setupColumn)
            .padding(Spacing.step24)
            .background(DesignColor.sheet)
        }
        .padding(Spacing.step24)
        .background(DesignColor.desk)
    }
}

#Preview("Light") {
    SetupWindowGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    SetupWindowGallery().preferredColorScheme(.dark)
}
#endif
