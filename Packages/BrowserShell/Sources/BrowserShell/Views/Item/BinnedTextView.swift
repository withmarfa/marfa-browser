import AppKit
import BrowserDesign
import SwiftUI

/// The text of an item in the Bin, in the system's text view: selectable and copyable, never editable.
///
/// The text view lays its text out as it is scrolled to, so a very long text shows at once, which a SwiftUI `Text` does
/// not. It fills the room it is given and scrolls inside itself, and holds the text byte for byte: no rich text, and no
/// substitution or detection changes a character.
struct BinnedTextView: NSViewRepresentable {
    let text: String
    let label: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(frame: .zero)
        let view = NSTextView(frame: .zero)
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.lineFragmentPadding = 0
        view.textContainerInset = .zero
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.importsGraphics = false
        view.drawsBackground = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.setAccessibilityLabel(label)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = TextStyle.reading.linePoints
        style.maximumLineHeight = TextStyle.reading.linePoints
        view.defaultParagraphStyle = style
        view.typingAttributes = Self.attributes(style)
        view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: Self.attributes(style)))
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, !view.string.utf8.elementsEqual(text.utf8) else { return }
        let attributes = Self.attributes(view.defaultParagraphStyle ?? .default)
        view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    private static func attributes(_ style: NSParagraphStyle) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: TextStyle.reading.pointSize),
            .foregroundColor: NSColor(DesignColor.text),
            .paragraphStyle: style,
        ]
    }
}
