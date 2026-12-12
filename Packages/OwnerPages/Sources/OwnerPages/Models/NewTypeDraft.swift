import Foundation

/// What the owner types in the New Type sheet, before the Marfa makes the type.
struct NewTypeDraft: Hashable, Sendable {
    var name = ""
    var label = ""
    var plural = ""

    /// Whether the owner has typed anything.
    var isStarted: Bool { !name.isEmpty || !label.isEmpty || !plural.isEmpty }

    /// Whether Create can make the type: a name the Marfa accepts and a label.
    var isValid: Bool { Self.isValidName(name) && !Self.trimmed(label).isEmpty }

    /// The type to make, with the spaces round its words taken off.
    var type: NewType { NewType(name: name, label: Self.trimmed(label), plural: Self.trimmed(plural)) }

    /// Whether a name is lower case letters, digits and dots, starting with a letter and not ending in a dot.
    static func isValidName(_ name: String) -> Bool {
        name.wholeMatch(of: /[a-z][a-z0-9]*(\.[a-z0-9]+)*/) != nil
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
