import AppKit
import SwiftUI

/// A plain multi-line field for text held byte for byte: a new item's text before the item exists, or a connector
/// setting that spans lines.
///
/// It has no box: it reads as the page's text and fills the room it is given, scrolling inside itself. The text is held
/// byte for byte as typed or pasted: it sets no rich text, and changes no typed word except as the Editor settings say
/// (curly quotes and dashes), so line endings, tabs and how a character is composed stay as they came, and a paste adds
/// no spaces. Its text starts at the leading edge of its frame, so it lines up with a heading above it in the same
/// column. Disabled, it takes no typing.
public struct PlainTextArea: NSViewRepresentable {
    @Binding private var text: String
    private let label: String
    private let fontSize: CGFloat
    private let usesSmartQuotes: Bool
    private let checksSpelling: Bool
    private let offersWritingTools: Bool
    private let keyboardRequest: Int?
    private let onEndEditing: (() -> Void)?

    /// Creates the field.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - label: What VoiceOver calls the field, such as Text.
    ///   - fontSize: The size of the text.
    ///   - usesSmartQuotes: Whether straight quotes and double hyphens become curly quotes and dashes as they are typed.
    ///   - checksSpelling: Whether misspelt words are marked as they are typed. None is corrected.
    ///   - offersWritingTools: Whether the system's Writing Tools can rewrite the text. A field that holds a value, not
    ///     prose, turns them off.
    ///   - keyboardRequest: Gives the field the keyboard once for each new value, as
    ///     ``SwiftUICore/View/takesKeyboard(once:selectsText:)`` does for a text field.
    ///   - onEndEditing: Called when the field gives up the keyboard.
    public init(
        text: Binding<String>, label: String, fontSize: CGFloat, usesSmartQuotes: Bool, checksSpelling: Bool,
        offersWritingTools: Bool = true, keyboardRequest: Int? = nil, onEndEditing: (() -> Void)? = nil
    ) {
        _text = text
        self.label = label
        self.fontSize = fontSize
        self.usesSmartQuotes = usesSmartQuotes
        self.checksSpelling = checksSpelling
        self.offersWritingTools = offersWritingTools
        self.keyboardRequest = keyboardRequest
        self.onEndEditing = onEndEditing
    }

    public func makeNSView(context: Context) -> Host {
        let host = Host(frame: .zero)
        host.holdText()
        let view = host.textView
        view.delegate = context.coordinator
        context.coordinator.textView = view
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.isAutomaticTextCompletionEnabled = false
        // Smart insert adds a space around a word pasted next to another.
        view.smartInsertDeleteEnabled = false
        view.textColor = Self.color
        view.insertionPointColor = .controlAccentColor
        view.string = text
        update(host, isEnabled: context.environment.isEnabled)
        return host
    }

    public func updateNSView(_ host: Host, context: Context) {
        context.coordinator.parent = self
        let view = host.textView
        // Setting the text while an input method composes commits the composition early.
        if !view.hasMarkedText(), !view.string.utf8.elementsEqual(text.utf8) {
            view.string = text
            // Undo would otherwise act on a range of the text that is gone, which AppKit raises as an exception.
            context.coordinator.undoManager.removeAllActions()
        }
        update(host, isEnabled: context.environment.isEnabled)
        host.request = keyboardRequest
        host.take()
    }

    /// While the field is disabled it takes no typing or paste, and its text can still be selected and copied.
    private func update(_ host: Host, isEnabled: Bool) {
        let view = host.textView
        view.isEditable = isEnabled
        view.isSelectable = true
        let font = NSFont.systemFont(ofSize: fontSize)
        if view.font != font {
            view.font = font
            view.typingAttributes[.font] = font
        }
        view.isAutomaticQuoteSubstitutionEnabled = usesSmartQuotes
        view.isAutomaticDashSubstitutionEnabled = usesSmartQuotes
        view.isContinuousSpellCheckingEnabled = checksSpelling
        view.writingToolsBehavior = offersWritingTools ? .default : .none
        view.setAccessibilityLabel(label)
    }

    public func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    private static var color: NSColor {
        NSColor(named: ColorAsset.text.rawValue, bundle: DesignResources.bundle) ?? .textColor
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PlainTextArea
        /// The field's own, so clearing it as the text is replaced leaves the window's other fields their undo.
        let undoManager = UndoManager()

        weak var textView: NSTextView?

        init(parent: PlainTextArea) {
            self.parent = parent
            super.init()
            // An undo or redo changes the text without `NSText.didChangeNotification`, so the binding is told here.
            // The observers go with the undo manager, which only this coordinator holds.
            for name in [NSNotification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(undoOrRedoChangedText), name: name, object: undoManager)
            }
        }

        @objc private func undoOrRedoChangedText(_ notification: Notification) {
            guard let textView else { return }
            sendText(of: textView)
        }

        public func undoManager(for view: NSTextView) -> UndoManager? { undoManager }

        public func textDidEndEditing(_ notification: Notification) { parent.onEndEditing?() }

        public func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            sendText(of: view)
        }

        private func sendText(of view: NSTextView) {
            guard !view.hasMarkedText() else { return }
            let text = view.string
            if !parent.text.utf8.elementsEqual(text.utf8) { parent.text = text }
        }
    }

    /// The scroll view that holds the text, and gives it the keyboard once for each request.
    public final class Host: NSScrollView {
        let textView = NSTextView(frame: .zero)
        var request: Int?
        private var answered: Int?

        func holdText() {
            textView.minSize = .zero
            textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            textView.isVerticallyResizable = true
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.textContainer?.widthTracksTextView = true
            documentView = textView
            drawsBackground = false
            hasVerticalScroller = true
            autohidesScrollers = true
            borderType = .noBorder
        }

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            take()
        }

        public override func layout() {
            super.layout()
            take()
        }

        // AppKit draws before it takes the next event, so a key pressed as the field is asked for reaches it.
        public override func viewWillDraw() {
            super.viewWillDraw()
            take()
        }

        func take() {
            guard let request, request != answered, let window else { return }
            if window.firstResponder === textView || window.makeFirstResponder(textView) { answered = request }
        }
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct PlainTextAreaGallery: View {
    @State private var text = "Halve the aubergines and score the flesh.\n\n\tBrush with the miso glaze."
    @State private var empty = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            PlainTextArea(
                text: $text, label: "Text", fontSize: TextStyle.body.pointSize, usesSmartQuotes: true,
                checksSpelling: false
            )
            .frame(height: 80)
            PlainTextArea(
                text: $empty, label: "Text", fontSize: TextStyle.body.pointSize, usesSmartQuotes: false,
                checksSpelling: false
            )
            .frame(height: 40)
        }
        .frame(width: PageWidth.reading.rawValue)
        .padding(Spacing.pageMargin)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    PlainTextAreaGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    PlainTextAreaGallery().preferredColorScheme(.dark)
}
#endif
