import AppKit
import Testing

/// What a window that is made but never shown gives VoiceOver, for tests that read and press its controls.
extension NSWindow {
    /// Has SwiftUI build the accessibility tree, which it does only for an app something reads.
    static func turnOnAccessibility() {
        let app = NSApplication.shared
        app.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        app.setValue(true, forKey: "accessibilityEnabled")
    }

    /// The elements of the window's accessibility tree, each with the words it reads.
    private var elements: [(element: NSObject, words: [String])] {
        var found: [(NSObject, [String])] = []
        func walk(_ element: Any) {
            guard let object = element as? NSObject else { return }
            var words: [String] = []
            for key in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"]
            where object.responds(to: NSSelectorFromString(key)) {
                if let text = object.value(forKey: key) as? String, !text.isEmpty { words.append(text) }
            }
            found.append((object, words))
            // A SwiftUI container gives its children without conforming to `NSAccessibilityProtocol`.
            let children = NSSelectorFromString("accessibilityChildren")
            guard object.responds(to: children) else { return }
            for child in object.perform(children)?.takeUnretainedValue() as? [Any] ?? [] { walk(child) }
        }
        walk(contentView as Any)
        return found
    }

    func shows(_ words: String) -> Bool { elements.contains { $0.words.contains(words) } }

    /// Presses the button that reads `title`, as VoiceOver does.
    func press(_ title: String) throws {
        let selector = NSSelectorFromString("accessibilityPerformPress")
        let button = try #require(
            elements.first { $0.words.contains(title) && $0.element.responds(to: selector) }?.element)
        typealias Press = @convention(c) (AnyObject, Selector) -> Bool
        #expect(unsafeBitCast(button.method(for: selector), to: Press.self)(button, selector))
    }
}
