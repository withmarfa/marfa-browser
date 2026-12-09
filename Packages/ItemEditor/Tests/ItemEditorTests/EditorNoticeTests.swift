import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

@testable import ItemEditor

/// A notice holds what happened as data, and its words are built from that data each time they are read.
@MainActor struct EditorNoticeTests {
    typealias Notice = EditorSession.Notice

    private let file = URL(fileURLWithPath: "/Users/someone/Unsaved Text/Lisbon – Text.md")

    @Test func aNoticeThatFollowsItsTextToANewFileChangesOnlyItsFile() {
        let moved = URL(fileURLWithPath: "/Users/someone/Unsaved Text/Lisbon – Text 2.md")
        var notice = Notice(
            kind: .refused, reason: .stated("Your Marfa won’t take this change."), part: .body,
            unsent: DocumentEdit(body: "A"), file: file)
        let before = notice

        notice.file = moved

        #expect(notice.kind == before.kind && notice.reason == before.reason && notice.unsent == before.unsent)
        #expect(notice.message.contains(moved.path))
        #expect(!notice.message.contains(file.path))
        #expect(notice.message.hasPrefix("Your Marfa won’t take this change. Your text stays here."))
    }

    @Test func aNoticeWhoseFileWentNamesNoFile() {
        var notice = Notice(kind: .held, reason: .stated("The text is too large to send"), part: .body, file: file)
        notice.file = nil

        #expect(notice.message == "The text is too large to send. Your text stays here.")
    }

    @Test func aReasonThatContainsAPathOrAFormatIsShownAsGiven() {
        let reason = "Couldn’t write to /Volumes/Data %@ 100%/notes."
        let notice = Notice(kind: .couldNotKeep, reason: .failed(reason), part: .body, file: file)

        #expect(notice.message.contains(reason))
        #expect(notice.message.contains(file.path))
    }

    @Test func theBinNoticeSaysTheTextSavesOnRestoreAndNeverThatTheItemWasDeleted() {
        let empty = Notice(kind: .inBin)
        let holding = Notice(kind: .inBin, unsent: DocumentEdit(body: "Typed"), file: file)

        for notice in [empty, holding] {
            #expect(notice.message.contains("in the Bin"))
            #expect(notice.message.contains("restored"))
            #expect(!notice.message.contains("deleted"))
            #expect(!notice.canTryAgain)
        }
        #expect(!empty.message.contains("/"))
        #expect(holding.message.contains(file.path))
    }

    @Test func twoNoticesOfOneKindSayWhichPartEachIsAbout() {
        func pair(_ kind: Notice.Kind, reason: Notice.Reason? = nil, file: URL?) -> (Notice, Notice) {
            (
                Notice(kind: kind, reason: reason, part: .title, unsent: DocumentEdit(title: "T"), file: file),
                Notice(kind: kind, reason: reason, part: .body, unsent: DocumentEdit(body: "T"), file: file)
            )
        }
        let pairs = [
            pair(.refused, reason: .stated("Your Marfa won’t take this change."), file: file),
            pair(.held, reason: .stated("The text is too large to send."), file: nil),
            pair(.couldNotKeep, reason: .failed("The disk is full."), file: file),
            pair(.inBin, file: file),
            pair(.keptAsCopy("copy"), file: nil),
            pair(.keptAsCopy("copy"), file: file),
        ]
        for (title, body) in pairs {
            #expect(title.message != body.message, "\(title.kind)")
            #expect(title.message.contains("title"), "\(title.message)")
            #expect(!body.message.contains("title"), "\(body.message)")
        }
    }

    @Test func theDeletedNoticeSaysTheTextGoesToAFileAndNeverThatItStaysHere() {
        let message = Notice(kind: .deleted).message

        #expect(message.contains("deleted"))
        #expect(message.contains("file"))
        #expect(!message.contains("stays here"))
    }

    @Test func onlyAHeldRefusedOrUnkeptSaveCanBeTriedAgain() {
        let again: [Notice.Kind] = [.held, .refused, .couldNotKeep]
        let not: [Notice.Kind] = [
            .keptAsCopy("copy"), .changedElsewhere, .inBin, .deleted, .pageTrouble, .foldedText, .keptInFile,
        ]
        #expect(again.allSatisfy { Notice(kind: $0).canTryAgain })
        #expect(!not.contains { Notice(kind: $0).canTryAgain })
    }

    @Test func aKeptCopyNoticeSaysWhatWasTypedSinceOnlyWhenItHoldsSome() {
        let plain = Notice(kind: .keptAsCopy("copy"))
        let since = Notice(kind: .keptAsCopy("copy"), unsent: DocumentEdit(body: "B"), file: file)

        #expect(!plain.message.contains("typed since"))
        #expect(since.message.contains("The text you typed since"))
        #expect(since.message.contains(file.path))
    }

    @Test func aStatedReasonEndsWithItsOwnStopOrOneIsAdded() {
        #expect(Notice.Reason.stated("Refused").words == "Refused.")
        #expect(Notice.Reason.stated("Refused?").words == "Refused?")
        #expect(Notice.Reason.stated("Refused.").words == "Refused.")
        #expect(Notice.Reason.failed("The disk is full.").words == "The text couldn’t be kept: The disk is full.")
    }

    @Test func textKeptInAFileSaysWhyAndWhere() {
        let late = Notice(kind: .keptInFile, reason: .reachedLate, unsent: DocumentEdit(body: "A"), file: file)
        let folded = Notice(kind: .foldedText, unsent: DocumentEdit(body: "A"), file: file)

        #expect(late.message.hasPrefix(Notice.Reason.reachedLate.words))
        #expect(late.message.hasSuffix("A copy of your text is in \(file.path)."))
        #expect(folded.message.hasPrefix("Some of what you typed reached a folded section"))
        #expect(folded.message.contains(file.path))
    }
}

/// Draws each kind of notice the editor shows to pictures, with no window on the screen, so it can be set beside the
/// design.
///
/// It runs only when `ITEM_EDITOR_RENDER_DIR` names a folder to write to:
///
///     ITEM_EDITOR_RENDER_DIR=/tmp/editor swift test --disable-keychain --filter NoticeRenderTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ITEM_EDITOR_RENDER_DIR"] != nil))
@MainActor struct NoticeRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEachKindOfNotice(colorScheme: ColorScheme) throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ITEM_EDITOR_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let view = Gallery()
            .environment(\.colorScheme, colorScheme)
            .environment(\.locale, Locale(identifier: "en_GB"))
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: folder.appending(path: "Notices-\(colorScheme == .dark ? "dark" : "light").png"))
    }

    private struct Gallery: View {
        typealias Notice = EditorSession.Notice

        private static let file = URL(
            fileURLWithPath: "/Users/someone/Library/Application Support/Marfa Browser/Unsaved Text/Lisbon – Text.md")
        private static let titleFile = URL(
            fileURLWithPath: "/Users/someone/Library/Application Support/Marfa Browser/Unsaved Text/Lisbon – Title.md")
        private static let typed = DocumentEdit(body: "Typed")
        private static let typedTitle = DocumentEdit(title: "Typed")

        private static let notices: [Notice] = [
            Notice(
                kind: .held, reason: .stated("The text is too large to send. Shorten it to save it."), part: .body,
                unsent: typed, file: file),
            Notice(
                kind: .refused, reason: .stated("Your Marfa won’t take this change."), part: .body, unsent: typed,
                file: file),
            Notice(
                kind: .refused, reason: .stated("Your Marfa won’t take this change."), part: .title,
                unsent: typedTitle, file: titleFile),
            Notice(kind: .couldNotKeep, reason: .failed("The disk is full."), part: .body, unsent: typed),
            Notice(kind: .keptAsCopy("copy")),
            Notice(kind: .keptAsCopy("copy"), part: .title, unsent: typedTitle, file: titleFile),
            Notice(kind: .keptAsCopy("copy"), part: .body, unsent: typed, file: file),
            Notice(kind: .changedElsewhere, part: .body),
            Notice(kind: .inBin),
            Notice(kind: .inBin, part: .title, unsent: typedTitle, file: titleFile),
            Notice(kind: .inBin, part: .body, unsent: typed, file: file),
            Notice(kind: .deleted),
            Notice(kind: .pageTrouble, reason: .stated("The editor stopped, so it was opened again.")),
            Notice(kind: .foldedText, unsent: typed, file: file),
            Notice(kind: .keptInFile, reason: .reachedLate, unsent: typed, file: file),
        ]

        var body: some View {
            VStack(spacing: Spacing.step8) {
                ForEach(Self.notices) { notice in
                    FloatingNotice(Text(notice.message), actions: actions(for: notice), edge: .top) {}
                }
            }
            .padding(Spacing.step24)
            .frame(width: 720)
            .background(DesignColor.sheet)
        }

        /// The actions `EditorPane` gives the notice, for one that holds no text of a copy.
        private func actions(for notice: Notice) -> [FloatingNotice.Action] {
            var titles: [String] = []
            if notice.canTryAgain { titles.append("Try Again") }
            if notice.unsent != nil { titles.append("Copy Text") }
            if notice.file != nil { titles.append("Show in Finder") }
            if case .keptAsCopy = notice.kind { titles.append("Open the Copy") }
            return titles.map { FloatingNotice.Action(Text(verbatim: $0)) {} }
        }
    }
}
