import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import PDFKit
import SwiftUI
import TestSupport
import Testing

import enum Marfa.Completeness
import enum Marfa.ItemState

@testable import BrowserShell

/// Draws each item page with fake data to a picture, with no window on the screen, to compare with the design.
///
/// It runs only when `BROWSER_SHELL_ITEM_RENDER_DIR` names a folder to write to.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_SHELL_ITEM_RENDER_DIR"] != nil))
@MainActor struct ItemRenderTests {
    private struct Case {
        var name: String
        var type: String
        var file: String?
        var width: CGFloat = 1040
        var beside = false
        var panel = false
        /// The desk's width where it is not the page's own, for a page drawn without its desk.
        var desk: CGFloat?
        var inBin = false
        var archived = false
        var notHere = false
        /// An item that was deleted: the Marfa has read every item and this one is not among them.
        var gone = false
        var detail: ItemDetail?
        var transcript: String?
        var messages: [ConversationMessage]?
        var table: TablePage?
        /// A page that cannot open another item, as in an item's own window.
        var cannotOpenItems = false
    }

    private static func field(_ name: String, _ label: String, _ kind: PropertyKind? = .text) -> TypeProperty {
        TypeProperty(name: name, label: label, change: kind.map { PropertyField(kind: $0) })
    }

    private static func choice(_ words: String...) -> PropertyKind { .choice(words.map(PropertyChoice.init)) }

    private static let entity: [TypeProperty] = [
        field("url", "URL", .url), field("description", "Description"),
        TypeProperty(name: "emails", label: "Emails", entryLinks: ["value": .email]),
        TypeProperty(name: "phones", label: "Phone Numbers"), TypeProperty(name: "addresses", label: "Addresses"),
        field("legal_name", "Legal Name"), field("founded", "Founded", .date),
    ]

    private static let sample = Date(timeIntervalSince1970: 1_780_000_000)
    private static func linked(_ title: String, _ type: String = "core.note") -> RelatedItem {
        RelatedItem(id: title, title: title, type: type)
    }

    private static let binnedText = """
        Four nights in Lisbon, 14 to 18 May.

        - Fly out on the Thursday morning
        - Stay in Alfama, near the tram

          Book the table at Taberna da Rua das Flores before we go.

        # Still to decide
        Whether to take the train to Sintra on the Saturday or the Sunday.
        """

    private let cases = [
        Case(name: "K04-note", type: "core.note", panel: true),
        Case(name: "K05-beside", type: "core.note", width: 560, beside: true),
        Case(name: "K06-picture", type: "core.file.image", file: "png", width: 720, beside: true),
        Case(
            name: "K06-picture-wide", type: "core.file.image", file: "png", width: 1384, beside: true, panel: true,
            desk: 1728),
        Case(name: "K04-note-wide", type: "core.note", width: 1440, panel: true, desk: 1728),
        Case(name: "A02-pdf", type: "core.file", file: "pdf", panel: true),
        Case(name: "A03-audio", type: "core.file.audio", file: "wav", panel: true),
        Case(name: "A12-web", type: "core.file.webpage", file: "html"),
        Case(name: "A13-text-file", type: "core.file", file: "txt", panel: true),
        Case(name: "A13-csv-file", type: "core.file", file: "csv"),
        Case(name: "A14-file-info", type: "core.file", file: "bin", panel: true),
        Case(
            name: "A05-task", type: "core.task", panel: true,
            detail: ItemDetail(
                tags: ["favorite", "travel", "planning"],
                properties: [
                    "status": .string("in_progress"), "due_at": .string("2026-06-14"), "priority": .string("high"),
                    "place": .string("Lisbon"),
                ],
                links: [
                    LinkGroup(kind: .inCollection, items: [linked("Portugal trip", "core.collection")]),
                    LinkGroup(kind: .references, items: [linked("Train times"), linked("Packing list")], more: 3),
                ],
                headings: [
                    .init(level: 2, text: "Plan"), .init(level: 2, text: "Tickets"), .init(level: 3, text: "Packing"),
                ])),
        Case(
            name: "A06-event", type: "core.event", panel: true,
            detail: ItemDetail(
                properties: [
                    "starts_at": .string("2026-06-14T09:30:00Z"), "place": .string("Café Tomas, Lisbon"),
                    "status": .string("confirmed"), "timezone": .string("Europe/Lisbon"),
                    "url": .string("https://example.com/coffee"),
                    "attendees": .array([.object(["name": .string("Tomas"), "response": .string("accepted")])]),
                ])),
        Case(
            name: "A07-unlisted-type", type: "app.thing", panel: true,
            detail: ItemDetail(
                properties: [
                    "title": .string("Sintra by train"), "colour": .string("teal"), "seats": .integer(4),
                    "notes": .string("Window seat\nif possible"),
                ])),
        Case(
            name: "A04-person", type: "core.entity.person", panel: true,
            detail: ItemDetail(
                tags: ["friends"],
                properties: [
                    "given_name": .string("Ana"), "family_name": .string("Silva"), "job_title": .string("Architect"),
                    "organization": .string("Atelier Sol"), "birthday": .string("1988-04-02"),
                    "emails": .array([.object(["value": .string("ana@example.com"), "label": .string("work")])]),
                    "phones": .array([.object(["value": .string("+351 912 345 678"), "label": .string("mobile")])]),
                ], links: [LinkGroup(kind: .subjectOf, items: [linked("Dinner in Sintra")])])),
        Case(
            name: "A04c-company", type: "core.entity", panel: true,
            detail: ItemDetail(
                properties: [
                    "url": .string("https://atelier-sol.example/"), "legal_name": .string("Atelier Sol Lda"),
                    "founded": .string("2011-09-01"),
                    "addresses": .array([
                        .object([
                            "street_address": .string("Rua das Flores 12"), "locality": .string("Porto"),
                            "postal_code": .string("4050-262"), "country": .string("Portugal"),
                        ])
                    ]),
                ])),
        Case(
            name: "K05-bookmark", type: "core.bookmark", panel: true,
            detail: ItemDetail(
                tags: ["reading"],
                properties: [
                    "url": .string("https://example.com/sintra-by-train"), "author": .string("M. Costa"),
                    "published_at": .string("2025-10-03"), "language": .string("pt"),
                    "description": .string("A slow guide to the line from Lisbon."),
                ])),
        Case(
            name: "A03b-transcript", type: "core.file.audio", file: "wav", panel: true,
            transcript: """
                WEBVTT

                00:00:00.000 --> 00:00:00.400
                We arrived at the station early.

                00:00:00.400 --> 00:00:00.900
                The train to Sintra leaves from platform four.

                00:00:00.900 --> 00:00:02.000
                It takes about forty minutes.
                """),
        Case(
            name: "K08-conversation", type: "core.conversation", panel: true,
            messages: [
                ConversationMessage(id: "1", author: "Ana", text: "Are we still on for Saturday?", sentAt: sample),
                ConversationMessage(
                    id: "2", author: "You", text: "Yes. I will bring the tickets.",
                    sentAt: sample.addingTimeInterval(240)),
                ConversationMessage(
                    id: "3", author: "Ana", text: nil, sentAt: sample.addingTimeInterval(86_400 * 2),
                    attachment: linked("Tickets.pdf", "core.file")),
            ]),
        Case(
            name: "K09-table", type: "core.table", panel: true,
            detail: ItemDetail(properties: ["body": .string("Monthly spending by category.")]),
            table: TablePage(
                columns: [
                    CardTable.Column("Category"), CardTable.Column("Amount", isNumber: true),
                    CardTable.Column("Paid"),
                ],
                rows: [
                    ("Rent", 1450.0, true), ("Groceries", 412.5, true), ("Energy", 96.0, false),
                    ("Transport", 128.4, true),
                ].enumerated().map { index, row in
                    TablePage.Row(id: "\(index)", cells: [.text(row.0), .number(row.1), .flag(row.2)])
                }, next: "more")),
        Case(
            name: "K09-table-empty", type: "core.table",
            table: TablePage(
                columns: [CardTable.Column("Category"), CardTable.Column("Amount", isNumber: true)], rows: [])),
        Case(
            name: "K09-table-in-bin", type: "core.table", inBin: true,
            table: TablePage(columns: [CardTable.Column("Category")], rows: [])),
        Case(
            name: "K05-bookmark-narrow", type: "core.bookmark", width: 420, beside: true,
            detail: ItemDetail(
                properties: ["url": .string("https://www.example.com/a/very/long/address/to/sintra-by-train/")])),
        Case(name: "N2-not-here", type: "core.note", notHere: true),
        Case(name: "item-gone", type: "core.note", gone: true),
        Case(
            name: "bin-note", type: "core.note", inBin: true,
            detail: ItemDetail(properties: ["body": .string(Self.binnedText)])),
        Case(name: "bin-note-not-here", type: "core.note", inBin: true),
        Case(
            name: "conflicted-copy", type: "core.note",
            detail: ItemDetail(conflictedCopyOf: .here(linked("Sintra by train")))),
        Case(
            name: "conflicted-copy-in-bin", type: "core.note", inBin: true,
            detail: ItemDetail(conflictedCopyOf: .here(linked("Sintra by train")))),
        Case(
            name: "conflicted-copy-own-window", type: "core.note",
            detail: ItemDetail(conflictedCopyOf: .here(linked("Sintra by train"))), cannotOpenItems: true),
        Case(
            name: "conflicted-copy-original-in-bin", type: "core.note",
            detail: ItemDetail(conflictedCopyOf: .inBin)),
        Case(
            name: "conflicted-copy-original-gone", type: "core.note",
            detail: ItemDetail(conflictedCopyOf: .notOnThisMac)),
        Case(
            name: "links-unread", type: "core.note", panel: true,
            detail: ItemDetail(tags: ["trip"], linksAreUnread: true)),
        Case(name: "N11b-archived-item", type: "core.note", archived: true),
    ]

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryPage(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_ITEM_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for textSize in OffscreenRender.textSizes {
            for item in cases {
                try await draw(item, in: colorScheme, at: textSize, to: folder)
            }
        }
    }

    private func draw(_ item: Case, in colorScheme: ColorScheme, at textSize: CGFloat, to folder: URL) async throws {
        let backend = FakeBackend()
        if let file = item.file { backend.fileURL = try Self.makeFile(file) }
        backend.detail = item.detail
        if let transcript = item.transcript {
            let url = FileManager.default.temporaryDirectory.appending(path: "t-\(UUID().uuidString).vtt")
            try transcript.write(to: url, atomically: true, encoding: .utf8)
            backend.transcriptID = "transcript"
            backend.fileURLs["transcript"] = url
        }
        if let messages = item.messages { backend.messagePages = [nil: MessagePage(messages: messages)] }
        if let table = item.table { backend.tablePages = [nil: table] }
        let source = FakeSource()
        if !item.notHere, !item.gone {
            source.world = [
                .make(
                    "item", title: "Sintra by train", type: item.type,
                    state: item.inBin ? .trashed : item.archived ? .archived : .active,
                    updated: .now)
            ]
        }
        let watcher = ItemWatcher(itemID: "item", source: source)
        if item.notHere, let listing = source.made.last { listing.completeness = .partial }
        let types = TypeNames([
            TypeEntry(id: "core.note", label: "Note", plural: "Notes", icon: "lucide:sticky-note"),
            TypeEntry(id: "core.file", label: "File", plural: "Files", icon: "lucide:file", isFile: true),
            TypeEntry(
                id: "core.file.image", label: "Image", plural: "Images", parent: "core.file", icon: "lucide:image",
                isFile: true),
            TypeEntry(
                id: "core.file.audio", label: "Audio", plural: "Audio", parent: "core.file", icon: "lucide:mic",
                isFile: true),
            TypeEntry(
                id: "core.task", label: "Task", plural: "Tasks", icon: "lucide:square-check",
                properties: [
                    Self.field("description", "Description"),
                    Self.field("due_at", "Due", .dateTime),
                    Self.field("status", "Status", Self.choice("not_started", "in_progress", "completed")),
                    Self.field("priority", "Priority", Self.choice("low", "medium", "high", "urgent")),
                    Self.field("place", "Place"),
                    Self.field("assignees", "Assignees", nil),
                ]),
            TypeEntry(
                id: "core.event", label: "Event", plural: "Events", icon: "lucide:calendar",
                properties: [
                    Self.field("starts_at", "Starts", .dateTime), Self.field("ends_at", "Ends", .dateTime),
                    Self.field("place", "Place"), Self.field("status", "Status", Self.choice("tentative", "confirmed")),
                    Self.field("url", "URL", .url), Self.field("timezone", "Time Zone"),
                    Self.field("attendees", "Attendees", nil),
                ]),
            TypeEntry(
                id: "core.bookmark", label: "Bookmark", plural: "Bookmarks", icon: "lucide:bookmark",
                properties: [
                    Self.field("url", "URL", .url), Self.field("description", "Description"),
                    Self.field("author", "Author"), Self.field("published_at", "Published", .dateTime),
                    Self.field("language", "Language"),
                ]),
            TypeEntry(
                id: "core.entity", label: "Company", plural: "Companies", icon: "lucide:building-2",
                properties: Self.entity),
            TypeEntry(
                id: "core.entity.person", label: "Person", plural: "People", parent: "core.entity", icon: "lucide:user",
                properties: Self.entity + [
                    Self.field("given_name", "Given Name"), Self.field("family_name", "Family Name"),
                    Self.field("organization", "Organization"), Self.field("job_title", "Job Title"),
                    Self.field("birthday", "Birthday", .date),
                ]),
            TypeEntry(
                id: "core.conversation", label: "Conversation", plural: "Conversations", icon: "lucide:message-square"),
            TypeEntry(id: "core.collection", label: "Collection", plural: "Collections", icon: "lucide:folder"),
            TypeEntry(id: "core.table", label: "Table", plural: "Tables", icon: "lucide:table"),
            TypeEntry(
                id: "core.file.webpage", label: "Web Page", plural: "Web Pages", parent: "core.file",
                icon: "lucide:globe", isFile: true),
        ])
        // The editor draws its heading in its own web page; this stands in for it, with the lines the shell chose.
        let panes = PaneProviders(editor: { _, heading in
            AnyView(
                PageContainer(.reading, top: .item) {
                    ItemHeading(Text(verbatim: "Sintra by train"), line: heading.line.map { Text(verbatim: $0) }) {
                        if let link = heading.link { HeadingLink(link.url, shown: link.shown) }
                    }
                } scrolling: {
                    PageColumn(.reading) {
                        Text(verbatim: "The editor goes here.").textStyle(.reading).padding(.top, Spacing.step24)
                        Spacer()
                    }
                })
        })
        var openItem: (@MainActor @Sendable (String) -> Void)?
        if !item.cannotOpenItems { openItem = { _ in } }
        let actions = ItemPageActions(
            close: {}, restore: {}, setTier: { _ in }, setArchived: { _ in }, setFavourite: { _ in true },
            openItem: openItem,
            copyLink: {}, openInWindow: {}, moveToBin: {}, fileCommands: ItemFileCommands())
        let unsaved = UnsavedText()
        let view = ItemPageHarness(
            watcher: watcher,
            context: ItemPageContext(
                panes: panes, files: backend, reader: backend, forms: backend, types: types, actions: actions,
                editing: PanelEditing(
                    backend: backend,
                    properties: PropertyEditModel(
                        editing: backend, unsaved: unsaved,
                        setAside: SetAsideChanges(editing: backend, unsaved: unsaved)),
                    unsaved: unsaved),
                webPictures: .ask),
            beside: item.beside, panel: item.panel
        )
        .environment(\.deskWidth, item.desk ?? item.width)
        .background(DesignColor.sheet)
        .frame(width: item.width, height: 700)
        let host = OffscreenHost(
            view.interfaceTextSize(textSize), in: colorScheme, size: NSSize(width: item.width, height: 700))
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(100))
            host.layout()
        }
        let name = "\(item.name)-\(colorScheme == .dark ? "dark" : "light").png"
        try host.write(to: OffscreenRender.url(folder.appending(path: name), at: textSize))
    }

    private static func makeFile(_ kind: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "item-render-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Sintra by train.\(kind)")
        switch kind {
        case "png":
            let image = NSImage(size: NSSize(width: 800, height: 500), flipped: false) { rect in
                NSColor.systemTeal.setFill()
                rect.fill()
                return true
            }
            let tiff = try #require(image.tiffRepresentation)
            let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            try png.write(to: url)
        case "pdf":
            var box = CGRect(x: 0, y: 0, width: 612, height: 792)
            let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
            for _ in 0..<3 {
                context.beginPDFPage(nil)
                context.setFillColor(NSColor.systemOrange.cgColor)
                context.fill(CGRect(x: 72, y: 600, width: 300, height: 40))
                context.endPDFPage()
            }
            context.closePDF()
        case "wav":
            try WaveformLevelsTests.tone(seconds: 40, loudFirstHalf: true).write(to: url)
        case "txt":
            let lines = (1...80).map { "Line \($0): book the 09:14 train to Sintra, and pack for the weekend." }
            try Data(lines.joined(separator: "\n").utf8).write(to: url)
        case "csv":
            try Data("Date,Event,Result\n2026-06-01,Backup,OK\n2026-06-02,Backup,OK\n2026-06-03,Backup,Failed\n".utf8)
                .write(to: url)
        case "bin":
            try Data((0..<2048).map { UInt8($0 % 251) }).write(to: url)
        default:
            try Data("<html><body><h1>Sintra by train</h1><p>A saved page.</p></body></html>".utf8).write(to: url)
        }
        return url
    }
}

struct ItemPageHarness: View {
    let watcher: ItemWatcher
    let context: ItemPageContext
    let beside: Bool
    @State var panel: Bool

    init(watcher: ItemWatcher, context: ItemPageContext, beside: Bool, panel: Bool) {
        self.watcher = watcher
        self.context = context
        self.beside = beside
        _panel = State(initialValue: panel)
    }

    var body: some View {
        ItemPageView(
            watcher: watcher, context: context, besideList: beside, panelShown: $panel
        )
    }
}
