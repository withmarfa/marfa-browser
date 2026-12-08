import AppKit
import SwiftUI

/// Search in the system's toolbar: a magnifying glass until it is clicked, then a field.
///
/// Escape, or emptying the field and leaving it, puts the glass back. SwiftUI's `searchable` cannot do this on macOS:
/// it has no folded form there, and it always goes to the toolbar's end. Put it in one toolbar item, whichever it
/// shows, and show the item's shared background while it is open.
public struct BarSearchToggle: View {
    @Binding private var text: String
    @Binding private var isOpen: Bool
    private let focusRequests: Int
    private let onSubmit: @MainActor () -> Void

    /// Creates the search.
    ///
    /// - Parameters:
    ///   - text: What is typed.
    ///   - isOpen: Whether the field shows.
    ///   - focusRequests: Asks the field to open and take the keyboard each time it changes.
    ///   - onSubmit: What Return does.
    public init(
        text: Binding<String>, isOpen: Binding<Bool>, focusRequests: Int = 0,
        onSubmit: @escaping @MainActor () -> Void
    ) {
        _text = text
        _isOpen = isOpen
        self.focusRequests = focusRequests
        self.onSubmit = onSubmit
    }

    public var body: some View {
        Group {
            if isOpen {
                HStack(spacing: Spacing.step6) {
                    SymbolIcon(.search, size: IconSize.barNavigation)
                        .foregroundStyle(DesignColor.textSecondary)
                    ToolbarSearchText(
                        text: $text, prompt: Words.search.string, focusRequests: focusRequests, onSubmit: onSubmit
                    ) {
                        text = ""
                        isOpen = false
                    }
                    if !text.isEmpty {
                        Button {
                            text = ""
                        } label: {
                            SymbolIcon(.clear, size: IconSize.smallButton)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(DesignColor.textSecondary)
                        .help(Text(Words.clear))
                        .accessibilityLabel(Text(Words.clear))
                    }
                }
                .padding(.horizontal, Spacing.fieldInset)
                .frame(width: PartSize.toolbarField)
            } else {
                Button {
                    isOpen = true
                } label: {
                    Label(Words.search, symbol: .search)
                }
                .help(Text(Words.search))
            }
        }
        .onChange(of: focusRequests) { isOpen = true }
    }
}

/// The field's text, in AppKit.
///
/// A SwiftUI text field in a toolbar item takes the keyboard only by chance when asked as it appears, and its field
/// editor handles Escape before SwiftUI sees it. This field asks for the keyboard once it is in the window, and its
/// delegate hears Escape and the end of editing.
private struct ToolbarSearchText: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    let focusRequests: Int
    let onSubmit: @MainActor () -> Void
    let onEnd: @MainActor () -> Void

    func makeNSView(context: Context) -> ToolbarSearchTextField {
        let field = ToolbarSearchTextField()
        field.delegate = context.coordinator
        update(field)
        return field
    }

    func updateNSView(_ field: ToolbarSearchTextField, context: Context) {
        context.coordinator.parent = self
        update(field)
        if context.coordinator.focusRequests != focusRequests {
            context.coordinator.focusRequests = focusRequests
            field.takeKeyboard()
        }
    }

    private func update(_ field: ToolbarSearchTextField) {
        if field.stringValue != text { field.stringValue = text }
        field.placeholderString = prompt
        field.setAccessibilityLabel(prompt)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ToolbarSearchText
        var focusRequests: Int

        init(parent: ToolbarSearchText) {
            self.parent = parent
            focusRequests = parent.focusRequests
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onEnd()
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit()
            default:
                return false
            }
            return true
        }

        /// Left empty, the field goes back to being a button.
        func controlTextDidEndEditing(_ notification: Notification) {
            if parent.text.isEmpty { parent.onEnd() }
        }
    }
}

private final class ToolbarSearchTextField: NSTextField {
    /// Set until the field has had the keyboard once.
    ///
    /// The toolbar moves its items between windows (full screen, the overflow menu), and an open field should not take
    /// the keyboard from the page each time.
    private var isAwaitingKeyboard = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isEditable = true
        isSelectable = true
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        lineBreakMode = .byTruncatingTail
        cell?.isScrollable = true
        cell?.wraps = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, isAwaitingKeyboard { takeKeyboard() }
    }

    func takeKeyboard() {
        isAwaitingKeyboard = true
        // The toolbar finishes placing its items after this returns; asked any sooner, the window keeps the keyboard
        // where it was.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, self.isAwaitingKeyboard else { return }
            if window.makeFirstResponder(self) { self.isAwaitingKeyboard = false }
        }
    }
}
