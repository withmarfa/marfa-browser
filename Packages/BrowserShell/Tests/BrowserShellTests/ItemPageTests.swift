import BrowserCore
import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import BrowserShell

@MainActor
struct ItemPageTests {
    private let types = TypeNames([
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        TypeEntry(id: "core.file", label: "File", plural: "Files", isFile: true),
        TypeEntry(id: "core.file.image", label: "Image", plural: "Images", parent: "core.file", isFile: true),
        TypeEntry(id: "core.file.audio", label: "Audio", plural: "Audio", parent: "core.file", isFile: true),
        TypeEntry(id: "core.file.video", label: "Video", plural: "Videos", parent: "core.file", isFile: true),
        TypeEntry(id: "core.file.webpage", label: "Web Page", plural: "Web Pages", parent: "core.file", isFile: true),
        TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
    ])

    @Test(arguments: [
        ("core.note", ItemPageKind.standard), ("core.task", .standard), ("core.person", .standard),
        ("core.file.image", .picture), ("core.file.audio", .audio), ("core.file.video", .video),
        ("core.file.webpage", .webPage), ("core.file", .standard), ("core.table", .table),
    ])
    func typeChoosesPage(type: String, expected: ItemPageKind) {
        #expect(ItemPageKind.of(type: type, in: types) == expected)
    }

    @Test func aTypeBeneathAFileTypeGetsItsViewer() {
        #expect(ItemPageKind.of(type: "core.file.image.screenshot", in: types) == .picture)
    }

    @Test func aPlainFileIsPlacedByWhatItHolds() {
        let plain = ItemPageKind.of(type: "core.file", in: types)
        #expect(ItemPageKind.holdsFile(type: "core.file", in: types))
        #expect(plain.refined(by: .pdf) == .pdf)
        #expect(plain.refined(by: .png) == .picture)
        #expect(plain.refined(by: .mpeg4Movie) == .video)
        #expect(plain.refined(by: .plainText) == .textFile)
        #expect(!ItemPageKind.holdsFile(type: "core.note", in: types))
    }

    @Test(arguments: ["txt", "csv", "md", "json", "log", "swift", "xml"])
    func aTextFileShowsItsTextAndNeverTheEditor(fileExtension: String) {
        let type = UTType(filenameExtension: fileExtension)
        #expect(ItemPageKind.standard.refined(by: type) == .textFile)
    }

    @Test(arguments: ["zip", "docx", "dmg", "numbers", "sqlite"])
    func aFileWithNoViewerGetsTheInfoPage(fileExtension: String) {
        #expect(ItemPageKind.standard.refined(by: UTType(filenameExtension: fileExtension)) == .fileInfo)
        #expect(ItemPageKind.standard.refined(by: nil) == .fileInfo)
    }

    @Test(arguments: [ItemFileLoad.State.none, .failed])
    func aFileItemWithNoFileNeverGetsTheEditor(state: ItemFileLoad.State) {
        #expect(ItemFileHost<EmptyView>.content(kind: .standard, wantsFile: true, state: state) == .problem)
        #expect(ItemFileHost<EmptyView>.content(kind: .picture, wantsFile: true, state: state) == .problem)
    }

    @Test func aTextFileOnAFileItemReachesItsTextAndABinaryReachesTheInfoPage() {
        let text = URL(filePath: "/tmp/Release checklist.txt")
        let table = URL(filePath: "/tmp/Backup log.csv")
        let archive = URL(filePath: "/tmp/Backup.zip")
        let content = ItemFileHost<EmptyView>.content
        #expect(content(.standard, true, .ready(text)) == .viewer(text, .textFile))
        #expect(content(.standard, true, .ready(table)) == .viewer(table, .textFile))
        #expect(content(.standard, true, .ready(archive)) == .viewer(archive, .fileInfo))
    }

    @Test func aTableShowsItsRowsInPlaceOfTheEditor() {
        #expect(ItemFileHost<EmptyView>.content(kind: .table, wantsFile: false, state: .none) == .table)
        #expect(!ItemPageKind.table.isViewer)
    }

    @Test func aNoteAndAnyItemWithNoFileOpenInTheEditor() {
        #expect(ItemFileHost<EmptyView>.content(kind: .standard, wantsFile: false, state: .loading) == .editor)
        #expect(ItemFileHost<EmptyView>.content(kind: .standard, wantsFile: false, state: .none) == .editor)
        #expect(ItemPageKind.of(type: "core.note", in: types) == .standard)
        #expect(!ItemPageKind.holdsFile(type: "core.note", in: types))
    }

    @Test func onlyAStandardPageIsRefinedByItsFile() {
        #expect(ItemPageKind.standard.refined(by: .pdf) == .pdf)
        #expect(ItemPageKind.audio.refined(by: .pdf) == .audio)
    }

    @Test func factsComeFromTheRow() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        var row = ItemRow.make("a", updated: now)
        row.created = now - 3 * day
        row.occurred = now - 3 * day
        row.sourceName = "Raindrop.io"
        let facts = ItemFacts.of(
            row, now: now, calendar: calendar, locale: Locale(identifier: "en_GB"))
        #expect(facts.map(\.label) == ["Created", "Edited", "Source"])
        #expect(facts[1].value.hasPrefix("Today, "))
        #expect(facts[2].value == "Raindrop.io")
    }

    @Test func aDateThatDiffersGetsItsOwnFact() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var row = ItemRow.make("a", updated: now)
        row.occurred = now - 40 * 86_400
        #expect(ItemFacts.of(row, now: now).map(\.label).contains("Date"))
    }

    @Test func anItemThatGoesWhileItsEditorIsOpenSaysItsTextIsKeptInAFile() {
        let source = FakeSource()
        source.world = [.make("a")]
        let watcher = ItemWatcher(itemID: "a", source: source)
        guard case .present = watcher.status else {
            Issue.record("The item was not there to open.")
            return
        }
        // The page showed the editor for the item, as `ItemPageView` records when the editor appears.
        let editorOpenFor: String? = "a"

        source.itemListing("a")?.rows = []

        #expect(watcher.status == .missing)
        let detail = ItemPageView.goneDetail(for: watcher.itemID, editorOpenFor: editorOpenFor)
        #expect(detail == ShellWords.itemGoneTextKept.string)
        #expect(detail.contains("kept in a file"))
        #expect(
            ItemPageView.goneDetail(for: "a", editorOpenFor: nil) == ShellWords.itemGoneHint.string,
            "No editor, no text.")
        #expect(ItemPageView.goneDetail(for: "a", editorOpenFor: "b") == ShellWords.itemGoneHint.string)
    }
}
