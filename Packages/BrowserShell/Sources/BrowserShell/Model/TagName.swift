import BrowserCore
import Foundation

/// What Marfa takes as a tag's name, so the app offers only a tag it can keep.
enum TagName {
    /// The longest a tag can be, in Unicode scalars, as Marfa limits it (`items/tag-text`).
    static let longest = 128

    /// Why a name cannot be a new tag.
    enum Problem: Hashable, Sendable {
        case tooLong
        /// `.` or `..`, which a path to the tag cannot name (`items/tag-dot-segment`).
        case dotSegment
        /// The tag the star keeps.
        case favourite
    }

    /// The name as typed, without the spaces and line breaks around it.
    static func cleaned(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Why the cleaned name cannot be made a tag, or `nil` where it can or where it is empty.
    static func problem(with name: String) -> Problem? {
        if name.unicodeScalars.count > longest { return .tooLong }
        if name == "." || name == ".." { return .dotSegment }
        if name == ItemDetail.favouriteTag { return .favourite }
        return nil
    }
}
