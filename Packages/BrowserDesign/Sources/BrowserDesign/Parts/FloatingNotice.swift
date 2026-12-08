import SwiftUI

/// A notice that floats over a page: what happened, the actions it needs, and Dismiss, on a floating surface.
///
/// It is solid with the floating shadow, or Liquid Glass, as the `interfaceStyle` environment value says, with corners
/// of 12 and its words 14 in from each side. It is as wide as it is given. The message, the actions and Dismiss share
/// one line while they fit; otherwise the message wraps to as many lines as it needs and the actions move under it,
/// wrapping onto as many lines as they need, so the actions never widen the notice and no word of the message is cut.
/// The actions are small gray buttons in the order given, and Dismiss is the small cross at the end.
///
/// It comes and goes with the window's motion, from `edge`. Animate the change that shows it with `motion(value:)` on
/// the container whose layout it moves.
public struct FloatingNotice: View {
    /// What kind of news the notice carries, which sets the icon before its message.
    public enum Tone: Sendable {
        /// No icon.
        case plain
        /// Something finished, such as items moved to the bin: a gray tick.
        case done
        /// Something went wrong: a red warning.
        case problem
    }

    /// One action a notice offers, such as Try Again.
    public struct Action {
        let title: Text
        let perform: @MainActor () -> Void

        /// Creates an action.
        ///
        /// - Parameters:
        ///   - title: The action's words.
        ///   - perform: What the action does.
        public init(_ title: Text, perform: @escaping @MainActor () -> Void) {
            self.title = title
            self.perform = perform
        }
    }

    private let message: Text
    private let tone: Tone
    private let actions: [Action]
    private let edge: Edge
    private let onDismiss: (@MainActor () -> Void)?

    /// Creates a notice.
    ///
    /// - Parameters:
    ///   - message: What happened.
    ///   - tone: What kind of news it is.
    ///   - actions: What the person can do about it, in order.
    ///   - edge: The edge the notice comes from and goes to.
    ///   - onDismiss: Dismisses the notice. With `nil`, it cannot be dismissed.
    public init(
        _ message: Text, tone: Tone = .plain, actions: [Action] = [], edge: Edge = .bottom,
        onDismiss: (@MainActor () -> Void)?
    ) {
        self.message = message
        self.tone = tone
        self.actions = actions
        self.edge = edge
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.textEdge) {
                icon
                message.fixedSize()
                Spacer(minLength: 0)
                HStack(spacing: Spacing.step6) { buttons }.fixedSize()
                dismiss
            }
            VStack(alignment: .trailing, spacing: Spacing.step8) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.textEdge) {
                    icon
                    message
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    dismiss
                }
                if !actions.isEmpty {
                    FlowLayout(spacing: Spacing.step6, alignment: .trailing) { buttons }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.horizontal, Spacing.statusInset)
        .padding(.vertical, Spacing.step8)
        .frame(maxWidth: .infinity).scaledFrame(minHeight: PartSize.notice)
        .floatingSurface(in: .rect(cornerRadius: Radius.float), shadow: .float)
        .transition(.motion(from: edge))
    }

    @ViewBuilder private var icon: some View {
        switch tone {
        case .plain: EmptyView()
        case .done: SymbolIcon(.check).foregroundStyle(DesignColor.textSecondary)
        case .problem: SymbolIcon(.warning).foregroundStyle(DesignColor.destructive)
        }
    }

    private var buttons: some View {
        ForEach(actions.indices, id: \.self) { index in
            CommandButton(isSmall: true, minimumWidth: 0, action: actions[index].perform) {
                actions[index].title
            }
        }
    }

    @ViewBuilder private var dismiss: some View {
        if let onDismiss {
            IconButton(.close, .dismiss, size: .small, iconSize: IconSize.mark, action: onDismiss)
        }
    }
}

#if DEBUG
struct FloatingNoticeGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step16) {
            FloatingNotice(
                Text(verbatim: "Moved 3 items to the bin"), tone: .done,
                actions: [.init(Text(verbatim: "Undo"), perform: nothing)], onDismiss: nothing)
            FloatingNotice(
                Text(verbatim: "Marfa didn’t take the change to “Tram 28”."), tone: .problem, onDismiss: nothing)
            FloatingNotice(
                Text(
                    verbatim:
                        "The text wasn’t saved. A copy of your text is in Lisbon in May (Text) 2026-12-08 09.14.md."),
                actions: [
                    .init(Text(Words.tryAgain), perform: nothing), .init(Text(verbatim: "Copy Text"), perform: nothing),
                    .init(Text(verbatim: "Show in Finder"), perform: nothing),
                ],
                onDismiss: nothing)
            FloatingNotice(Text(verbatim: "Saved as a copy, “Lisbon in May (2)”."), onDismiss: nil)
        }
        .frame(width: 560)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    FloatingNoticeGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    FloatingNoticeGallery().preferredColorScheme(.dark)
}

#Preview("Glass") {
    FloatingNoticeGallery().environment(\.interfaceStyle, .glass)
}
#endif
