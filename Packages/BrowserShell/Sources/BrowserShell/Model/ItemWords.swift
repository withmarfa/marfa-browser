import Foundation

/// The words of the item pages that no other part of the app shares.
enum ItemWords {
    static var notOnThisMacYet: String { String(localized: "Not on this Mac yet", bundle: .module) }
    static var opensWhenItArrives: String { String(localized: "It opens here when it arrives.", bundle: .module) }
    static var openOriginal: String { String(localized: "Open Original", bundle: .module) }
    static var openOriginalFromMainWindow: String {
        String(localized: "Open it from the main window.", bundle: .module)
    }
    static var originalInBin: String { String(localized: "The original is in the Bin.", bundle: .module) }
    static var originalNotOnThisMac: String { String(localized: "The original isn’t on this Mac.", bundle: .module) }
    static var readingFile: String { String(localized: "Reading the file…", bundle: .module) }
    static var cantShowFile: String { String(localized: "Can’t show this file", bundle: .module) }
    static var cantShowFileHint: String {
        String(localized: "Marfa Browser can’t read it here. Quick Look may still show it.", bundle: .module)
    }
    static var file: String { String(localized: "File", bundle: .module) }
    static var openWith: String { String(localized: "Open With…", bundle: .module) }
    static var openWithPrompt: String { String(localized: "Open", bundle: .module) }
    static var openWithMessage: String { String(localized: "Choose an app to open the file with.", bundle: .module) }
    /// The submenu of the apps that open a file.
    static var openWithMenu: String { String(localized: "Open With", bundle: .module) }
    /// The Mac's default app for a file, in the Open With menu, such as `Preview (default)`.
    static func defaultApp(_ name: String) -> String { String(localized: "\(name) (default)", bundle: .module) }
    static var otherApp: String { String(localized: "Other…", bundle: .module) }
    static var saveCopy: String { String(localized: "Save a Copy…", bundle: .module) }
    static var print: String { String(localized: "Print…", bundle: .module) }
    static var fileNotOnThisMac: String { String(localized: "The file isn’t on this Mac right now.", bundle: .module) }
    static var cantReadFile: String { String(localized: "The file couldn’t be read.", bundle: .module) }
    static func cantOpenFile(in app: String) -> String {
        String(localized: "\(app) couldn’t open the file.", bundle: .module)
    }
    static var cantSaveCopy: String { String(localized: "The copy couldn’t be saved there.", bundle: .module) }
    static var cantPrintFile: String { String(localized: "This file can’t be printed.", bundle: .module) }
    static var fileText: String { String(localized: "File text", bundle: .module) }
    /// A file's type and its size, such as `Plain Text, 1.2 MB`.
    static func typeAndSize(_ type: String, _ size: String) -> String {
        String(localized: "\(type), \(size)", bundle: .module)
    }
    static var created: String { String(localized: "Created", bundle: .module) }
    static var edited: String { String(localized: "Edited", bundle: .module) }
    static var date: String { String(localized: "Date", bundle: .module) }
    static var source: String { String(localized: "Source", bundle: .module) }
    static var today: String { String(localized: "Today", bundle: .module) }
    static var yesterday: String { String(localized: "Yesterday", bundle: .module) }
    static var fileShowsWhenRestored: String {
        String(localized: "The file shows once the item is restored.", bundle: .module)
    }
    static var textShowsWhenRestored: String {
        String(localized: "The text isn’t on this Mac. It shows once the item is restored.", bundle: .module)
    }
    static var cantReadText: String {
        String(localized: "Marfa Browser can’t read the text right now.", bundle: .module)
    }
    static var playbackProblem: String { String(localized: "This file can’t be played.", bundle: .module) }
    static var webPicturesNotLoaded: String {
        String(localized: "Pictures from websites aren’t loaded.", bundle: .module)
    }
    static var loadPictures: String { String(localized: "Load Pictures", bundle: .module) }

    /// A day and a time, in the order the language puts them, such as `Today, 09:14`.
    static func dayAndTime(_ day: String, _ time: String) -> String {
        String(localized: "\(day), \(time)", bundle: .module)
    }
}
