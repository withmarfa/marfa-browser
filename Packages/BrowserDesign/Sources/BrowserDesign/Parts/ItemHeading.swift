import AppKit
import SwiftUI

/// An item's heading at the top of its page: its title in Large Title, the line under it that says when the item was
/// edited, saved or recorded, and what the item adds under that line, such as a bookmark's link.
///
/// It has two forms. In the editable form the title is a plain text field the person types into, with no box, so the
/// heading reads as it does when the item is only read; in the read-only form it is text. A long title wraps to four
/// lines in the field, which scrolls past them while the person types, and to as many as it needs as text. The line,
/// such as "Edited today at 09:14", is Callout in the quiet gray, 6 under the title, and the detail starts 16 under the
/// line. Put it at the top of a ``PageColumn``, in the column the item's text is read in.
///
/// The heading only draws. Whatever owns the title saves it, registers the field with the app's list of unsaved text
/// and says what Return does.
public struct ItemHeading<Detail: View>: View {
    private enum Title {
        case field(
            Binding<String>, placeholder: String, onSubmit: @MainActor () -> Void,
            onLock: @MainActor (Range<Int>) -> Void)
        case text(Text)
    }

    private let title: Title
    private let line: Text?
    private let detail: Detail

    /// Creates a heading whose title the person can change.
    ///
    /// - Parameters:
    ///   - title: The item's title.
    ///   - placeholder: What the field shows while the title is empty, such as Title.
    ///   - line: When the item was edited or saved, from `Words.edited(_:)` or `Words.saved(_:)`, or `nil` for an
    ///     item with no saved time.
    ///   - onSubmit: What Return in the title does, such as moving to the item's text.
    ///   - onLock: Called when the field is disabled while it has the keyboard, with where its caret or selection
    ///     was in the title's UTF-16 text, so a page that takes its place can put the caret back.
    ///   - detail: What shows under the line, such as a ``HeadingLink``.
    public init(
        title: Binding<String>, placeholder: String, line: Text? = nil,
        onSubmit: @escaping @MainActor () -> Void = {}, onLock: @escaping @MainActor (Range<Int>) -> Void = { _ in },
        @ViewBuilder detail: () -> Detail
    ) {
        self.title = .field(title, placeholder: placeholder, onSubmit: onSubmit, onLock: onLock)
        self.line = line
        self.detail = detail()
    }

    /// Creates a heading that is only read, for a page that cannot change its title, such as a recording's.
    ///
    /// - Parameters:
    ///   - title: The item's name.
    ///   - line: When the item was edited or recorded, from `Words.edited(_:)` or `Words.recorded(_:)`, or `nil` for
    ///     none.
    ///   - detail: What shows under the line.
    public init(_ title: Text, line: Text? = nil, @ViewBuilder detail: () -> Detail) {
        self.title = .text(title)
        self.line = line
        self.detail = detail()
    }

    public var body: some View {
        // A stack puts no space beside a part that draws nothing, so a heading with no detail ends at its line.
        VStack(alignment: .leading, spacing: Spacing.step16) {
            VStack(alignment: .leading, spacing: Spacing.step6) {
                titleView
                if let line {
                    line
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
            detail
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var titleView: some View {
        switch title {
        case .field(let text, let placeholder, let onSubmit, let onLock):
            TitleField(text: text, placeholder: placeholder, onSubmit: onSubmit, onLock: onLock)
        case .text(let text):
            text
                .textStyle(.largeTitle)
                .foregroundStyle(DesignColor.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

extension ItemHeading where Detail == EmptyView {
    /// Creates a heading whose title the person can change, with nothing under its line.
    ///
    /// - Parameters:
    ///   - title: The item's title.
    ///   - placeholder: What the field shows while the title is empty, such as Title.
    ///   - line: When the item was edited or saved, or `nil` for an item with no saved time.
    ///   - onSubmit: What Return in the title does, such as moving to the item's text.
    ///   - onLock: Called when the field is disabled while it has the keyboard, with where its caret was.
    public init(
        title: Binding<String>, placeholder: String, line: Text? = nil, onSubmit: @escaping @MainActor () -> Void = {},
        onLock: @escaping @MainActor (Range<Int>) -> Void = { _ in }
    ) {
        self.init(title: title, placeholder: placeholder, line: line, onSubmit: onSubmit, onLock: onLock) {
            EmptyView()
        }
    }

    /// Creates a heading that is only read, with nothing under its line.
    ///
    /// - Parameters:
    ///   - title: The item's name.
    ///   - line: When the item was edited or recorded, or `nil` for none.
    public init(_ title: Text, line: Text? = nil) {
        self.init(title, line: line) { EmptyView() }
    }
}

/// The title's field, in AppKit.
///
/// SwiftUI's vertical text field is as tall as its lines, but SwiftUI snaps its frame to the screen's pixels, which
/// can leave it a fraction of a point shorter than its last line, and AppKit then draws no last line. This field
/// rounds its height up to a whole point, so it shows every line it makes room for.
struct TitleField: NSViewRepresentable {
    /// The most lines a title takes in its field before it scrolls inside the field.
    static let lines = 4

    @Binding var text: String
    let placeholder: String
    let onSubmit: @MainActor () -> Void
    var onLock: @MainActor (Range<Int>) -> Void = { _ in }

    func makeNSView(context: Context) -> NSTextField {
        let field = KeyboardTellingField()
        field.onKeyboard = { [coordinator = context.coordinator] editor in coordinator.follow(editor) }
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = false
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        field.maximumNumberOfLines = Self.lines
        field.font = Self.font
        field.textColor = NSColor(named: ColorAsset.text.rawValue, bundle: DesignResources.bundle)
        field.delegate = context.coordinator
        update(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        update(field)
        let isEnabled = context.environment.isEnabled
        if !isEnabled {
            if field.currentEditor() != nil { field.window?.makeFirstResponder(nil) }
            if let caret = context.coordinator.caret {
                context.coordinator.caret = nil
                onLock(caret)
            }
        }
        field.isEnabled = isEnabled
    }

    private func update(_ field: NSTextField) {
        // Setting the text while an input method composes commits the composition early.
        if !Self.isComposing(field), !field.stringValue.utf8.elementsEqual(text.utf8) { field.stringValue = text }
        if field.placeholderAttributedString?.string != placeholder {
            field.placeholderAttributedString = NSAttributedString(
                string: placeholder,
                attributes: [
                    .font: Self.font,
                    .foregroundColor: NSColor(named: ColorAsset.textTertiary.rawValue, bundle: DesignResources.bundle)
                        ?? .placeholderTextColor,
                ])
            field.setAccessibilityLabel(placeholder)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField, context: Context) -> CGSize? {
        guard let cell = field.cell?.copy() as? NSCell else { return nil }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? .greatestFiniteMagnitude
        // SwiftUI lays out the field's alignment rectangle, and the field draws its text in its wider frame.
        let insets = field.alignmentRectInsets
        let bounds = NSRect(
            x: 0, y: 0, width: width + insets.left + insets.right, height: .greatestFiniteMagnitude)
        cell.stringValue = text.isEmpty ? placeholder : text
        let size = cell.cellSize(forBounds: bounds)
        cell.stringValue = Array(repeating: "M", count: Self.lines).joined(separator: "\n")
        let most = cell.cellSize(forBounds: bounds).height
        return CGSize(
            width: width == .greatestFiniteMagnitude ? (size.width - insets.left - insets.right).rounded(.up) : width,
            height: min(size.height, most).rounded(.up))
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    private static func isComposing(_ field: NSTextField) -> Bool {
        (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
    }

    /// The design's Large Title, in AppKit: the system's text style, which carries its own line height.
    private static var font: NSFont {
        let style = NSFont.preferredFont(forTextStyle: .largeTitle).fontDescriptor
        return NSFont(
            descriptor: style.addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.bold]]),
            size: 0) ?? .systemFont(ofSize: TextStyle.largeTitle.pointSize, weight: .bold)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        private static let undoNames: [Notification.Name] = [.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange]

        var parent: TitleField
        private weak var field: NSTextField?
        /// Where the caret or the selection is in the title while the field has the keyboard.
        ///
        /// SwiftUI disables the field, which drops the keyboard and the field's editor, before it updates the view,
        /// so the caret is kept as it moves.
        var caret: Range<Int>?

        init(parent: TitleField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            write(field)
        }

        // Undo and redo change the field editor's text with no `controlTextDidChange` or `NSText.didChangeNotification`.
        func controlTextDidBeginEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField, let undo = field.currentEditor()?.undoManager
            else { return }
            stopObservingUndo()
            self.field = field
            for name in Self.undoNames {
                NotificationCenter.default.addObserver(self, selector: #selector(didUndo(_:)), name: name, object: undo)
            }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            stopObservingUndo()
            NotificationCenter.default.removeObserver(
                self, name: NSTextView.didChangeSelectionNotification, object: nil)
            caret = nil
        }

        /// Keeps where the caret is in `editor`, which the field edits its title in from now.
        func follow(_ editor: NSText) {
            NotificationCenter.default.removeObserver(
                self, name: NSTextView.didChangeSelectionNotification, object: nil)
            caret = Range(editor.selectedRange)
            NotificationCenter.default.addObserver(
                self, selector: #selector(didChangeSelection(_:)), name: NSTextView.didChangeSelectionNotification,
                object: editor)
        }

        @objc private func didChangeSelection(_ notification: Notification) {
            guard let editor = notification.object as? NSText else { return }
            caret = Range(editor.selectedRange)
        }

        @objc private func didUndo(_: Notification) {
            guard let field, field.currentEditor() != nil else { return }
            write(field)
        }

        private func stopObservingUndo() {
            for name in Self.undoNames {
                NotificationCenter.default.removeObserver(self, name: name, object: nil)
            }
            field = nil
        }

        /// Gives the binding the field's text once an input method has committed it.
        private func write(_ field: NSTextField) {
            guard !TitleField.isComposing(field) else { return }
            let text = field.stringValue
            if !parent.text.utf8.elementsEqual(text.utf8) { parent.text = text }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.onSubmit()
            return true
        }
    }
}

/// A text field that says when it takes the keyboard, with the editor it then edits in.
private final class KeyboardTellingField: NSTextField {
    var onKeyboard: (@MainActor (NSText) -> Void)?

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if let editor = currentEditor() { onKeyboard?(editor) }
        return true
    }
}

/// The link under a bookmark's heading: the link icon and the address without its scheme, in the accent, on one line.
///
/// It opens the address in the person's default browser. A long address is cut in its middle, so its site and its
/// end both show.
public struct HeadingLink: View {
    private let url: URL
    private let shown: String

    /// Creates the link.
    ///
    /// - Parameters:
    ///   - url: The address it opens.
    ///   - shown: The address as the page shows it, such as `carris.pt/en/tram-28`.
    public init(_ url: URL, shown: String) {
        self.url = url
        self.shown = shown
    }

    public var body: some View {
        Link(destination: url) {
            HStack(spacing: Spacing.step8) {
                SymbolIcon(.link, size: IconSize.smallButton)
                Text(verbatim: shown)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .textStyle(.body)
            .foregroundStyle(.accentText)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: url.absoluteString))
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct ItemHeadingGallery: View {
    @State private var title = "Lisbon in May: what we decided"
    @State private var long =
        "A title long enough that it has to wrap onto a second line, then a third and a fourth, in the reading column "
        + "of the page, which is as wide as the Editor settings say"
    @State private var word = "Donaudampfschifffahrtsgesellschaftskapitänswitwenrentenversicherungsanstalt"
    @State private var empty = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step32) {
            ItemHeading(
                title: $title, placeholder: "Title", line: Text(Words.edited("today at 09:14")))
            ItemHeading(
                title: .constant("Tram 28: the full route"), placeholder: "Title",
                line: Text(Words.saved("yesterday at 18:52"))
            ) {
                if let url = URL(string: "https://carris.pt/en/tram-28") {
                    HeadingLink(url, shown: "carris.pt/en/tram-28")
                }
            }
            ItemHeading(title: $long, placeholder: "Title", line: Text(Words.edited("just now")))
            ItemHeading(title: $word, placeholder: "Title")
            ItemHeading(title: $empty, placeholder: "Title")
            ItemHeading(
                Text(verbatim: "Walk from Belém to Cais do Sodré"), line: Text(Words.recorded("yesterday at 11:48")))
        }
        .frame(width: PageWidth.reading.rawValue)
        .padding(Spacing.pageMargin)
        .padding(.top, Spacing.step8)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    ItemHeadingGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ItemHeadingGallery().preferredColorScheme(.dark)
}
#endif
