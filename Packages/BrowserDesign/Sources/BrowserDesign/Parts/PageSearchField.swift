import AppKit
import SwiftUI

/// The system's search field, inside a page rather than a window's toolbar.
///
/// SwiftUI's `searchable` puts the field in the window's toolbar, and a settings window then changes size and title
/// from one pane to the next. This is the same control inside the page. It filters as the person types, and Escape
/// clears it. Each time `focusRequests` changes, the field takes the keyboard, as a page's Find command asks.
public struct PageSearchField: View {
    @Binding private var text: String
    private let prompt: String
    private let focusRequests: Int
    @Environment(\.interfaceTextSize) private var textSize

    /// - Parameters:
    ///   - text: The words to search for.
    ///   - prompt: What the field says before anything is typed.
    ///   - focusRequests: A count the page raises to give the field the keyboard.
    public init(text: Binding<String>, prompt: String, focusRequests: Int = 0) {
        _text = text
        self.prompt = prompt
        self.focusRequests = focusRequests
    }

    /// SwiftUI gives a hosted control the environment's control size, so the size that fits the words goes there.
    public var body: some View {
        SearchFieldControl(text: $text, prompt: prompt, focusRequests: focusRequests, textSize: textSize)
            .controlSize(ControlSize(textSize: textSize))
    }
}

/// The AppKit field ``PageSearchField`` shows.
private struct SearchFieldControl: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    let focusRequests: Int
    let textSize: CGFloat

    func makeNSView(context: Context) -> NSSearchField {
        let field = ScaledSearchField()
        field.placeholderString = prompt
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        context.coordinator.focusRequests = focusRequests
        size(field)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text { field.stringValue = text }
        if field.placeholderString != prompt { field.placeholderString = prompt }
        size(field)
        if context.coordinator.focusRequests != focusRequests {
            context.coordinator.focusRequests = focusRequests
            field.window?.makeFirstResponder(field)
        }
    }

    /// The field's words and magnifier follow the interface's text size; at the base size the system's stay.
    private func size(_ field: NSSearchField) {
        let points = TextScale.points(TextStyle.baseSize, textSize: textSize)
        if field.font?.pointSize != points { field.font = .systemFont(ofSize: points) }
        (field.cell as? ScaledSearchFieldCell)?.magnifierPoints = textSize == TextStyle.baseSize ? nil : points
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        var focusRequests = 0

        init(text: Binding<String>) { self.text = text }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            text.wrappedValue = field.stringValue
        }

        func searchFieldDidEndSearching(_ sender: NSSearchField) {
            text.wrappedValue = ""
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation(_:)), !text.wrappedValue.isEmpty else {
                return false
            }
            control.stringValue = ""
            text.wrappedValue = ""
            return true
        }
    }
}

/// A search field whose magnifier grows with its words and sits centred on the field.
final class ScaledSearchField: NSSearchField {
    override class var cellClass: AnyClass? {
        get { ScaledSearchFieldCell.self }
        set {}
    }
}

/// The cell of ``ScaledSearchField``.
///
/// The system draws the magnifier at the control size's own size and at the top of a field made taller for larger
/// words, so the cell draws it at the words' size, centred down the field, and starts the words after it.
final class ScaledSearchFieldCell: NSSearchFieldCell {
    /// The height of the words the magnifier matches, or `nil` for the system's magnifier.
    var magnifierPoints: CGFloat? {
        didSet {
            guard magnifierPoints != oldValue else { return }
            resetSearchButtonCell()
        }
    }

    /// A new control size brings the system's magnifier back, so the larger one goes back on after it.
    override var controlSize: NSControl.ControlSize {
        didSet { resetSearchButtonCell() }
    }

    override func resetSearchButtonCell() {
        super.resetSearchButtonCell()
        guard let magnifierPoints else { return }
        let configuration = NSImage.SymbolConfiguration(pointSize: magnifierPoints, weight: .regular, scale: .small)
        guard
            let image = NSImage(systemSymbolName: Symbol.search.systemName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        else { return }
        image.isTemplate = true
        searchButtonCell?.image = image
        searchButtonCell?.alternateImage = image
    }

    override func searchButtonRect(forBounds rect: NSRect) -> NSRect {
        let system = super.searchButtonRect(forBounds: rect)
        let size = searchButtonCell?.image?.size ?? system.size
        let width = max(system.width, size.width + system.minX - rect.minX)
        let height = min(rect.height, max(system.height, size.height))
        return NSRect(x: system.minX, y: rect.midY - height / 2, width: width, height: height)
    }

    override func searchTextRect(forBounds rect: NSRect) -> NSRect {
        let system = super.searchTextRect(forBounds: rect)
        let button = searchButtonRect(forBounds: rect)
        let shift = max(0, button.maxX - super.searchButtonRect(forBounds: rect).maxX)
        return NSRect(x: system.minX + shift, y: system.minY, width: system.width - shift, height: system.height)
    }
}
