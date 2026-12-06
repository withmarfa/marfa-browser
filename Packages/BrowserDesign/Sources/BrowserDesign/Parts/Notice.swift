import SwiftUI

/// The notices on Home: quiet lines in one hairline group, so that they never read as Favourites.
///
/// Put a ``Notice`` in it for each one, newest first. With none, draw no group at all.
public struct Notices<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        Group(subviews: content) { notices in
            VStack(spacing: 0) {
                ForEach(notices.indices, id: \.self) { index in
                    if index > 0 {
                        Divider()
                    }
                    notices[index]
                }
            }
        }
        .clipShape(.rect(cornerRadius: Radius.surface))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(DesignColor.line, lineWidth: 1)
        }
    }
}

/// One notice: what happened, why it matters in the quiet gray, then at most one action and Dismiss.
///
/// It is at least 38 high, with its words 12 in from the left and Dismiss 6 in from the right. The first part is one
/// line and the detail is cut with an ellipsis, so the action and Dismiss never move. A notice with nothing to do
/// has no action, and one that cannot be dismissed has no Dismiss.
public struct Notice: View {
    private let text: Text
    private let detail: Text?
    private let actionTitle: Text?
    private let onAction: (@MainActor () -> Void)?
    private let onDismiss: (@MainActor () -> Void)?

    /// Creates a notice.
    ///
    /// - Parameters:
    ///   - text: What happened.
    ///   - detail: Why it matters.
    ///   - actionTitle: The action's words, such as Sign In. With `nil`, the notice has no action.
    ///   - onAction: What the action does.
    ///   - onDismiss: Dismisses the notice. With `nil`, it cannot be dismissed.
    public init(
        _ text: Text, detail: Text? = nil, actionTitle: Text? = nil, onAction: (@MainActor () -> Void)? = nil,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        self.text = text
        self.detail = detail
        self.actionTitle = actionTitle
        self.onAction = onAction
        self.onDismiss = onDismiss
    }

    public var body: some View {
        // The detail's ideal width is its least: an ellipsis and a few letters. When even that does not fit beside
        // the rest, the first form is passed over and the notice has no detail at all, so a stray letter never draws.
        ViewThatFits(in: .horizontal) {
            line(showsDetail: true)
            line(showsDetail: false)
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.leading, Spacing.textEdge)
        .padding(.trailing, Spacing.step6)
        .frame(maxWidth: .infinity, minHeight: PartSize.notice, alignment: .leading)
    }

    private func line(showsDetail: Bool) -> some View {
        HStack(spacing: Spacing.related) {
            text
                .lineLimit(1)
                .layoutPriority(1)
            if showsDetail, let detail {
                detail
                    .foregroundStyle(DesignColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(
                        minWidth: 0, idealWidth: PartSize.noticeDetailMinimum, maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            if let actionTitle, let onAction {
                Button(action: onAction) { actionTitle.padding(.horizontal, Spacing.step6) }
                    .buttonStyle(.borderless)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .foregroundStyle(.accentText)
                    .layoutPriority(2)
            }
            if let onDismiss {
                IconButton(.close, .dismiss, size: .small, iconSize: IconSize.mark, action: onDismiss)
                    .layoutPriority(2)
            }
        }
    }
}

#if DEBUG
struct NoticeGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            Notices {
                Notice(
                    Text(verbatim: "Marfa Browser can’t change backups."),
                    detail: Text(verbatim: "You didn’t allow it when you signed in."),
                    actionTitle: Text(verbatim: "Sign In Again"), onAction: nothing)
                Notice(
                    Text(Words.cantConnect), detail: Text(verbatim: "This is how it was today at 09:16."),
                    actionTitle: Text(Words.tryAgain), onAction: nothing, onDismiss: nothing)
                Notice(Text(verbatim: "Your key for Todoist expires on Friday."), onDismiss: nothing)
            }
            .frame(width: 640)
            Notices {
                Notice(
                    Text(verbatim: "A notice whose first part is long enough to need the whole line to itself"),
                    detail: Text(verbatim: "and whose detail is cut"), actionTitle: Text(Words.extend),
                    onAction: nothing,
                    onDismiss: nothing)
            }
            .frame(width: 420)
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    NoticeGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    NoticeGallery().preferredColorScheme(.dark)
}
#endif
