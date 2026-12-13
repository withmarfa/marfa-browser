import BrowserCore
import Foundation

/// The words of Quick Add, the New menu and adding files that take a name, a count or another value.
extension Words {
    // MARK: Quick Add
    static func quickAddPlaceholder(_ type: String) -> String { text("quickAdd.placeholder", "New \(type)") }

    static func quickAddNewTag(_ name: String) -> String { text("quickAdd.newTag", "New Tag “\(name)”") }

    /// A type chosen to make that can no longer be made here, by its name.
    static func cannotMake(_ type: String) -> String {
        text("quickAdd.cannotMake", "Items of type “\(type)” can’t be made in Marfa Browser.")
    }

    static func added(_ name: String) -> String { text("quickAdd.added", "Added “\(name)”") }

    static func addedWithoutParent(_ name: String, reason: String) -> String {
        text("quickAdd.addedWithoutParent", "Added “\(name)”, but it couldn’t go under its parent: \(reason)")
    }

    // MARK: Why an item cannot be made yet
    static func newItemProblem(_ problem: NewItemProblem) -> String {
        switch problem {
        case .needsTitle: newItemNeedsTitle.string
        case .needsText: newItemNeedsText.string
        case .needs(let label): text("newItem.needs", "\(label) is required")
        case .cannotSet(let label): text("newItem.cannotSet", "\(label) can’t be set in Marfa Browser")
        case .invalid(let label, let entry):
            switch entry {
            case .notANumber: text("newItem.needsNumber", "\(label) needs a number")
            case .notWhole: text("newItem.needsWholeNumber", "\(label) needs a whole number")
            case .notAnAddress: text("newItem.needsWebAddress", "\(label) needs a web address")
            case .notAnEmail: text("newItem.needsEmail", "\(label) needs an email address")
            }
        case .notAField(let name): text("newItem.notAField", "This type has no field \(name)")
        case .noTitleField: newItemNoTitleField.string
        }
    }

    /// Why a make failed, in words to show.
    static func makingProblem(_ error: any Error) -> String {
        if let problem = error as? NewItemProblem { return newItemProblem(problem) }
        return ErrorWords.reason(for: error)
    }

    // MARK: The New menu
    static func newType(_ name: String) -> String { text("newMenu.newType", "New \(name)") }

    // MARK: Adding files
    static func addFilesTitle(_ count: Int, to collection: String?) -> String {
        if let collection { return text("addFiles.titleTo", "Add \(count) Files to \(collection)") }
        return text("addFiles.title", "Add \(count) Files")
    }

    /// What the dialog says of the files the Marfa already holds.
    static func filesHeld(_ count: Int, of total: Int) -> String {
        if count == total { return total == 1 ? filesHeldOne.string : filesHeldAll.string }
        return text("addFiles.heldSome", "\(count) are already in your Marfa.")
    }

    static func filesAddedTo(_ count: Int, collection: String) -> String {
        text("addFiles.addedTo", "Added \(count) files to \(collection).")
    }

    static func filesNotJoined(_ count: Int, collection: String) -> String {
        text("addFiles.notJoined", "\(count) files were added but couldn’t join \(collection).")
    }

    /// Why a quit stops while the Add Files dialog lists files it has not added.
    static func filesNotAddedYet(_ count: Int) -> String {
        text("addFiles.notAddedYet", "\(count) files you chose haven’t been added.")
    }

    /// What the dialog says of the files it could not add, which stay in its list for Add to try again.
    static func filesFailed(_ count: Int) -> String {
        text("addFiles.failed", "\(count) files couldn’t be added. Choose Add to try again.")
    }

    static func filesSkipped(_ count: Int) -> String {
        text("addFiles.skipped", "Skipped \(count) files already in your Marfa.")
    }
}
