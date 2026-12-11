import BrowserCore
import Foundation

/// The words of Quick Add, the New menu and adding files.
extension Words {
    // MARK: Quick Add
    static var quickAdd: String { String(localized: "Quick Add", bundle: .module) }
    static var quickAddType: String { String(localized: "Type", bundle: .module) }
    static var quickAddTag: String { String(localized: "Tag", bundle: .module) }
    static var quickAddParent: String { String(localized: "Parent", bundle: .module) }
    static var quickAddCollection: String { String(localized: "Collection", bundle: .module) }
    static var quickAddProperty: String { String(localized: "Property", bundle: .module) }
    static var quickAddIn: String { String(localized: "In", bundle: .module) }
    static var quickAddTierTip: String {
        String(localized: "Library or Feed (⌥⇥)", bundle: .module)
    }
    static var quickAddAdd: String { String(localized: "Add", bundle: .module) }
    static var quickAddAddAndOpen: String { String(localized: "Add and Open", bundle: .module) }
    static var quickAddAddText: String { String(localized: "Add Text", bundle: .module) }
    static var quickAddNotAdded: String {
        String(localized: "Quick Add adds an item only when you choose Add.", bundle: .module)
    }
    static var noticeOpen: String { String(localized: "Open", bundle: .module) }

    static func quickAddPlaceholder(_ type: String) -> String {
        String(localized: "New \(type)", bundle: .module)
    }

    static func quickAddNewTag(_ name: String) -> String {
        String(localized: "New Tag “\(name)”", bundle: .module)
    }

    /// A type chosen to make that can no longer be made here, by its name.
    static func cannotMake(_ type: String) -> String {
        String(localized: "Items of type “\(type)” can’t be made in Marfa Browser.", bundle: .module)
    }

    static func added(_ name: String) -> String {
        String(localized: "Added “\(name)”", bundle: .module)
    }

    static func addedWithoutParent(_ name: String, reason: String) -> String {
        String(localized: "Added “\(name)”, but it couldn’t go under its parent: \(reason)", bundle: .module)
    }

    // MARK: A new item's page
    static var newItemTitle: String { String(localized: "Title", bundle: .module) }
    static var newItemText: String { String(localized: "Text", bundle: .module) }
    static var newItemNotAdded: String {
        String(localized: "A new item is added only when you choose Add.", bundle: .module)
    }
    static var newItemLeaveTitle: String { String(localized: "Discard this new item?", bundle: .module) }
    static var newItemLeaveMessage: String {
        String(localized: "What you’ve typed won’t be added to your Marfa.", bundle: .module)
    }
    static var keepEditing: String { String(localized: "Keep Editing", bundle: .module) }
    static var yes: String { String(localized: "Yes", bundle: .module) }
    static var no: String { String(localized: "No", bundle: .module) }

    // MARK: Why an item cannot be made yet

    static func newItemProblem(_ problem: NewItemProblem) -> String {
        switch problem {
        case .needsTitle: String(localized: "Title is required", bundle: .module)
        case .needsText: String(localized: "Text is required", bundle: .module)
        case .needs(let label): String(localized: "\(label) is required", bundle: .module)
        case .cannotSet(let label): String(localized: "\(label) can’t be set in Marfa Browser", bundle: .module)
        case .invalid(let label, let entry):
            switch entry {
            case .notANumber: String(localized: "\(label) needs a number", bundle: .module)
            case .notWhole: String(localized: "\(label) needs a whole number", bundle: .module)
            case .notAnAddress: String(localized: "\(label) needs a web address", bundle: .module)
            case .notAnEmail: String(localized: "\(label) needs an email address", bundle: .module)
            }
        case .notAField(let name): String(localized: "This type has no field \(name)", bundle: .module)
        case .noTitleField: String(localized: "This type has no title", bundle: .module)
        }
    }

    /// Why a make failed, in words to show.
    static func makingProblem(_ error: any Error) -> String {
        if let problem = error as? NewItemProblem { return newItemProblem(problem) }
        return error.localizedDescription
    }

    // MARK: The New menu
    static var newMenuRecent: String { String(localized: "Recent", bundle: .module) }
    static var newMenuAllTypes: String { String(localized: "All Types", bundle: .module) }

    static func newType(_ name: String) -> String {
        String(localized: "New \(name)", bundle: .module)
    }

    // MARK: Adding files
    static var alreadyInMarfa: String { String(localized: "Already in Marfa", bundle: .module) }
    static var skipFilesInMarfa: String { String(localized: "Skip files already in your Marfa", bundle: .module) }
    static var copiesUnchecked: String {
        String(localized: "Copies can’t be checked now, so every file will be added.", bundle: .module)
    }

    static func addFilesTitle(_ count: Int, to collection: String?) -> String {
        switch (count, collection) {
        case (1, nil): String(localized: "Add 1 File", bundle: .module)
        case (_, nil): String(localized: "Add \(count) Files", bundle: .module)
        case (1, let name?): String(localized: "Add 1 File to \(name)", bundle: .module)
        case (_, let name?): String(localized: "Add \(count) Files to \(name)", bundle: .module)
        }
    }

    static func filesHeld(_ count: Int, of total: Int) -> String {
        switch (count, total) {
        case (1, 1): String(localized: "It’s already in your Marfa.", bundle: .module)
        case (1, _): String(localized: "One is already in your Marfa.", bundle: .module)
        case (_, _) where count == total: String(localized: "They’re all already in your Marfa.", bundle: .module)
        default: String(localized: "\(count) are already in your Marfa.", bundle: .module)
        }
    }

    static func filesAddedTo(_ count: Int, collection: String) -> String {
        count == 1
            ? String(localized: "Added 1 file to \(collection).", bundle: .module)
            : String(localized: "Added \(count) files to \(collection).", bundle: .module)
    }

    static func filesNotJoined(_ count: Int, collection: String) -> String {
        count == 1
            ? String(localized: "1 file was added but couldn’t join \(collection).", bundle: .module)
            : String(localized: "\(count) files were added but couldn’t join \(collection).", bundle: .module)
    }

    static var fileIsFolder: String { String(localized: "Folders can’t be added.", bundle: .module) }
    static var fileUnreadable: String { String(localized: "This file can’t be read.", bundle: .module) }

    /// Names the Add Files dialog where a quit says what it holds.
    static var addFilesWork: String { String(localized: "Add Files", bundle: .module) }
    /// Why a quit stops when files being added have not finished in time, and what quitting then leaves.
    static var filesStillAdding: String {
        String(localized: "Files are still being added. If you quit, some may not be added.", bundle: .module)
    }

    /// Why a quit stops while the Add Files dialog lists files it has not added.
    static func filesNotAddedYet(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 file you chose hasn’t been added.", bundle: .module)
            : String(localized: "\(count) files you chose haven’t been added.", bundle: .module)
    }

    /// What the dialog says of the files it could not add, which stay in its list for Add to try again.
    static func filesFailed(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 file couldn’t be added. Choose Add to try again.", bundle: .module)
            : String(localized: "\(count) files couldn’t be added. Choose Add to try again.", bundle: .module)
    }

    static func filesSkipped(_ count: Int) -> String {
        count == 1
            ? String(localized: "Skipped 1 file already in your Marfa.", bundle: .module)
            : String(localized: "Skipped \(count) files already in your Marfa.", bundle: .module)
    }
}
