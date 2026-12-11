import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Reads the text of a file for ``TextFileViewer``.
enum FileText {
    /// The largest file shown as text: one megabyte.
    static let sizeCap = 1_048_576

    /// The text of the file at `url`, or `nil` when it is over `cap` bytes, is not valid UTF-8 or holds a null byte.
    static func text(at url: URL, cap: Int = sizeCap) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: cap + 1), data.count <= cap, !data.contains(0),
            var text = String(data: data, encoding: .utf8)
        else { return nil }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return text
    }

    /// The same, away from the caller's actor, because a megabyte takes long enough to stall the window.
    @concurrent static func read(_ url: URL) async -> String? { text(at: url) }
}

/// The words of a file's type and size under its name, such as `Plain Text, 1.2 MB`.
enum FileDescription {
    static func of(_ url: URL) -> String {
        let type = UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? Words.file.string
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        guard let bytes else { return type }
        return Words.typeAndSize(type, bytes.formatted(.byteCount(style: .file)))
    }
}

/// A file with no viewer of its own: its name, type and size, with Quick Look and Open With.
struct FileInfoPage: View {
    let url: URL
    /// Asks which app to open the file with, or `nil` where the page offers no Open With.
    let openWith: (@MainActor () -> Void)?
    @State private var preview: URL?

    var body: some View {
        let page = EmptyState(
            Text(verbatim: url.lastPathComponent), detail: Text(verbatim: FileDescription.of(url)),
            actionTitle: Text(verbatim: BrowserCommand.quickLook.title), actionSymbol: .quickLook,
            onAction: { preview = url }
        )
        Group {
            if let openWith {
                page.otherAction(Text(verbatim: Words.openWith.string), action: openWith)
            } else {
                page
            }
        }
        .quickLookPreview($preview)
    }
}

/// A text file's text, read only, in a monospaced selectable view; the file's information when it cannot be read as
/// text.
struct TextFileViewer: View {
    let url: URL
    let openWith: (@MainActor () -> Void)?
    @State private var text: String?
    @State private var isReading = true

    var body: some View {
        Group {
            if let text {
                ReadOnlyText(text: text).id(url)
            } else if isReading {
                LoadingSpinner(Text(verbatim: Words.readingFile.string))
            } else {
                FileInfoPage(url: url, openWith: openWith)
            }
        }
        .task(id: url) {
            isReading = true
            text = await FileText.read(url)
            isReading = false
        }
    }
}

/// An `NSTextView` that shows text and takes none: it selects and copies, and a typed character changes nothing.
struct ReadOnlyText: NSViewRepresentable {
    let text: String
    @Environment(\.interfaceTextSize) private var textSize
    /// Read so the text takes the new colour when the appearance changes.
    // periphery:ignore - Declared so the view updates when the appearance changes.
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.allowsUndo = false
            view.drawsBackground = false
            view.textContainerInset = NSSize(width: Spacing.pageMargin, height: Spacing.pageMargin)
            view.setAccessibilityLabel(Words.fileText.string)
            view.string = text
            style(view)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let view = scroll.documentView as? NSTextView { style(view) }
    }

    private func style(_ view: NSTextView) {
        let size = TextStyle.body.pointSize(textSize: textSize)
        view.font = .monospacedSystemFont(ofSize: size, weight: .regular)
        view.textColor = NSColor(DesignColor.text)
    }
}
