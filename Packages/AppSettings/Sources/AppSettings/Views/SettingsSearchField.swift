import AppKit
import BrowserDesign
import SwiftUI

/// The system's search field, for a page of a settings window.
///
/// SwiftUI's `searchable` puts the field in the window's toolbar, and a settings window then changes size and title
/// from one pane to the next. This is the same control inside the page. It filters as the person types and Escape
/// clears it.
struct SettingsSearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    @Environment(\.interfaceTextSize) private var textSize

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        size(field)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text { field.stringValue = text }
        if field.placeholderString != prompt { field.placeholderString = prompt }
        size(field)
    }

    /// The field's words and control size follow the interface's text size; at the base size the system's stay.
    private func size(_ field: NSSearchField) {
        guard textSize != TextStyle.baseSize else { return }
        let controlSize = NSControl.ControlSize(textSize: textSize)
        guard field.controlSize != controlSize else { return }
        field.controlSize = controlSize
        field.font = .systemFont(ofSize: TextScale.points(TextStyle.baseSize, textSize: textSize))
        field.invalidateIntrinsicContentSize()
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>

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

extension NSControl.ControlSize {
    /// The control size ``SwiftUI/ControlSize/init(textSize:)`` gives, for an AppKit control.
    fileprivate init(textSize: CGFloat) {
        switch ControlSize(textSize: textSize) {
        case .mini: self = .mini
        case .small: self = .small
        case .large: self = .large
        case .extraLarge: self = .extraLarge
        default: self = .regular
        }
    }
}
