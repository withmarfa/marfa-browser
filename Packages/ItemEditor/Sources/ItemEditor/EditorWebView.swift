import SwiftUI

/// Shows the controller's web view.
struct EditorWebView: NSViewRepresentable {
    let controller: EditorPageController

    func makeNSView(context: Context) -> NSView {
        controller.webView
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
