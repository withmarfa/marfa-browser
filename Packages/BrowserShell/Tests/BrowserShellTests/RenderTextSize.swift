import CoreGraphics
import Foundation

/// The interface's text sizes the render tests draw each picture at, so a frame that holds text and does not follow
/// the size shows.
///
/// A picture is drawn at 11 points, the least Settings allows, at the base size of 13 and at 24, the most. A name ends
/// in its size, such as `K01-Home-light-24pt.png`, except at the base size.
enum RenderTextSize {
    static let all: [CGFloat] = [11, 13, 24]

    /// `url` with the text size before its extension, or `url` itself at the base size.
    static func url(_ url: URL, at textSize: CGFloat) -> URL {
        guard textSize != 13 else { return url }
        let name = url.deletingPathExtension().lastPathComponent + "-\(Int(textSize))pt"
        return url.deletingLastPathComponent().appending(path: name).appendingPathExtension(url.pathExtension)
    }
}
