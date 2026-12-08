import CoreGraphics
import Foundation

/// The interface's text size the render tests draw at: `BROWSER_TEXT_SIZE` in points, or the base size.
///
///     BROWSER_TEXT_SIZE=24 BROWSER_SHELL_RENDER_DIR=/tmp/shell-24 swift test --disable-keychain --filter ShellRenderTests
enum RenderTextSize {
    static var points: CGFloat {
        ProcessInfo.processInfo.environment["BROWSER_TEXT_SIZE"].flatMap(Double.init).map { CGFloat($0) } ?? 13
    }
}
