import Foundation

/// What the owner types in the New Type sheet, before the Marfa makes the type.
struct NewTypeDraft: Hashable, Sendable {
    var name = ""
    var label = ""
    var plural = ""

    /// The longest identifier the Marfa takes, `user.` included.
    static let maximumIdentifierLength = 128
    /// The owner's prefix, which every type the owner makes starts with.
    static let prefix = "user."

    /// Whether the owner has typed anything.
    var isStarted: Bool { !name.isEmpty || !label.isEmpty || !plural.isEmpty }

    /// Whether Create can make the type: a name the Marfa accepts and a label.
    var isValid: Bool { Self.isValidName(name) && !Self.trimmed(label).isEmpty }

    /// The type to make, with the spaces round its words taken off.
    var type: NewType { NewType(name: name, label: Self.trimmed(label), plural: Self.trimmed(plural)) }

    /// Whether a name is one the Marfa takes after `user.`.
    ///
    /// The Marfa's grammar (`conformance/spec/types.md`, `types/id-grammar`) takes dot-separated segments, each a lower
    /// case letter then lower case letters, digits, hyphens or underscores, and the whole identifier at most 128
    /// characters, `user.` included.
    static func isValidName(_ name: String) -> Bool {
        name.wholeMatch(of: /[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)*/) != nil
            && (prefix + name).count <= maximumIdentifierLength
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
