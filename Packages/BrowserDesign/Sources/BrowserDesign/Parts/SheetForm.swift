import SwiftUI

/// What a small sheet holds: a title that says what will happen, one line under it, what the sheet asks for, and the
/// buttons at its foot.
///
/// Put it inside the system's `sheet`, which gives the window, the veil and the corners. It is 440 wide, with its words
/// and buttons 20 in from the edge, and its buttons at the right with the main one last. The message is optional, and
/// so is the body: with neither, the title sits over the buttons. A long title or message wraps.
public struct SheetForm<Content: View, Foot: View>: View {
    private let title: Text
    private let message: Text?
    private let content: Content
    private let hasContent: Bool
    private let foot: Foot
    private let width: CGFloat

    /// Creates a small sheet's layout.
    ///
    /// - Parameters:
    ///   - title: What will happen, in a few words.
    ///   - message: What follows from it, in one line.
    ///   - width: ``PartSize/dialog``, or ``PartSize/wideDialog`` for a sheet of settings.
    ///   - content: What the sheet asks for: a text field, a pop-up.
    ///   - foot: The buttons, Cancel first and the main one last.
    public init(
        _ title: Text, message: Text? = nil, width: CGFloat = PartSize.dialog, @ViewBuilder content: () -> Content,
        @ViewBuilder foot: () -> Foot
    ) {
        self.title = title
        self.message = message
        self.width = width
        self.content = content()
        self.hasContent = true
        self.foot = foot()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Spacing.step6) {
                title.textStyle(.title3)
                if let message {
                    message.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if hasContent {
                VStack(alignment: .leading, spacing: Spacing.step12) { content }
                    .padding(.vertical, Spacing.step16)
            } else {
                Spacer().frame(height: Spacing.dialogInset)
            }
            HStack(spacing: Spacing.step8) {
                Spacer(minLength: 0)
                foot
            }
        }
        .padding(Spacing.dialogInset)
        .scaledFrame(width: width)
        .background(DesignColor.raised)
    }
}

extension SheetForm where Content == EmptyView {
    /// Creates a small sheet's layout with nothing to ask for, only the title, the message and the buttons.
    public init(_ title: Text, message: Text? = nil, @ViewBuilder foot: () -> Foot) {
        self.title = title
        self.message = message
        self.width = PartSize.dialog
        self.content = EmptyView()
        self.hasContent = false
        self.foot = foot()
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct SheetFormGallery: View {
    @State private var name = ""

    var body: some View {
        VStack(spacing: Spacing.step24) {
            SheetForm(
                Text(Words.rename), message: Text(Words.cantUndo),
                content: { BoxedTextField(Text(Words.columnName), text: $name) },
                foot: {
                    CommandButton(.cancel, action: nothing)
                    CommandButton(.rename, .main, action: nothing)
                })
            SheetForm(
                Text(Words.emptyListTitle),
                foot: {
                    CommandButton(.cancel, action: nothing)
                    CommandButton(.done, .main, action: nothing).disabled(true)
                })
        }
        .padding(Spacing.step24)
        .background(DesignColor.desk)
    }
}

#Preview("Light") {
    SheetFormGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    SheetFormGallery().preferredColorScheme(.dark)
}
#endif
