import Foundation

/// What the owner types in the Add Field row of a type's page, before the field is added.
struct NewFieldDraft: Hashable, Sendable {
    var name = ""
    /// The Marfa's name for the kind, such as `string`.
    var kind = "string"
    /// The choices of a choice field, separated by commas.
    var choices = ""
    var isRequired = false

    /// The kinds the owner can add.
    ///
    /// A status field needs its words, which this row does not take yet.
    static let kinds = ["string", "number", "integer", "boolean", "date", "datetime", "url", "email", "enum"]

    /// Whether the owner has typed anything.
    var isStarted: Bool { !name.isEmpty || !choices.isEmpty }

    /// A field's name is a lower case letter, then letters, digits or underscores, up to 63 characters, and a choice
    /// field has at least one choice.
    var isValid: Bool {
        guard name.wholeMatch(of: /[a-z][a-z0-9_]{0,62}/) != nil else { return false }
        return kind != "enum" || !choiceList.isEmpty
    }

    var choiceList: [String] {
        choices.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The field to add.
    var field: NewTypeField {
        NewTypeField(
            name: name, label: name, kind: kind, choices: choiceList, isRequired: isRequired, isSearchable: false)
    }
}
