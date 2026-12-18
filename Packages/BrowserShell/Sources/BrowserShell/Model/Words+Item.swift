import Foundation

/// The words of the item pages that take a name, a size or another value.
extension Words {
    /// The Mac's default app for a file, in the Open With menu, such as `Preview (default)`.
    static func defaultApp(_ name: String) -> String { text("itemFile.defaultApp", "\(name) (default)") }

    static func cantOpenFile(in app: String) -> String {
        text("itemFile.cantOpenFile", "\(app) couldn’t open the file.")
    }

    /// A file's type and its size, such as `Plain Text, 1.2 MB`.
    static func typeAndSize(_ type: String, _ size: String) -> String {
        text("itemFile.typeAndSize", "\(type), \(size)")
    }

    /// A day and a time, in the order the language puts them, such as `Today, 09:14`.
    static func dayAndTime(_ day: String, _ time: String) -> String {
        text("itemFile.dayAndTime", "\(day), \(time)")
    }

    /// Today's time, as a deleted item's row says when it went to the Bin: `Today, 09:14`.
    static func todayWithTime(_ time: String) -> String { text("lists.todayWithTime", "Today, \(time)") }

    /// When an open task is due, on its card, such as `Due 9 Jan`.
    static func cardDue(_ day: String) -> String { text("lists.cardDue", "Due \(day)") }

    /// A picture's size in pixels, such as `4032 × 3024`.
    static func pictureDimensions(width: Int, height: Int) -> String {
        text("itemPage.pictureDimensions", "\(width) × \(height)")
    }

    /// A recording's speed, such as `1.5×`.
    static func speed(_ speed: Float) -> String { text("playback.speed", "\(speed.formatted())×") }
}
