import AppKit
import BrowserCore
import BrowserDesign
import PDFKit
import SwiftUI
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
        var inBin = false
        var notHere = false
    }

    private let cases = [
        Case(name: "K04-note", type: "core.note", panel: true),
        Case(name: "K05-beside", type: "core.note", width: 560, beside: true),
        Case(name: "K06-picture", type: "core.file.image", file: "png", width: 720, beside: true),
        Case(name: "A02-pdf", type: "core.file", file: "pdf", panel: true),
        Case(name: "A03-audio", type: "core.file.audio", file: "wav", panel: true),
        Case(name: "A12-web", type: "core.file.webpage", file: "html"),
        Case(name: "N2-not-here", type: "core.note", notHere: true),
        Case(name: "bin-note", type: "core.note", inBin: true),
    ]

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryPage(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_ITEM_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for item in cases {
            try await draw(item, in: colorScheme, to: folder)
        }
    }

    private func draw(_ item: Case, in colorScheme: ColorScheme, to folder: URL) async throws {
        let backend = FakeBackend()
        if let file = item.file { backend.fileURL = try Self.makeFile(file) }
        let source = FakeSource()
        if !item.notHere {
            source.world = [
                .make(
                    "item", title: "Sintra by train", type: item.type, state: item.inBin ? .trashed : .active,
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
                id: "core.file.webpage", label: "Web Page", plural: "Web Pages", parent: "core.file",
                icon: "lucide:globe", isFile: true),
        ])
        let panes = PaneProviders(editor: { _ in
            AnyView(
                PageColumn(.reading) {
                    Text(verbatim: "Sintra by train").textStyle(.largeTitle).padding(.top, Spacing.step32)
                    Text(verbatim: "The editor goes here.").padding(.top, Spacing.step12)
                    Spacer()
                })
        })
        let actions = ItemPageActions(
            close: {}, putBack: {}, setTier: { _ in }, setArchived: { _ in }, setFavourite: { _ in }, openItem: { _ in },
            copyLink: {}, openInWindow: {}, moveToBin: {})
        let view = ItemPageHarness(
            watcher: watcher,
            context: ItemPageContext(panes: panes, files: backend, reader: backend, types: types, actions: actions),
            beside: item.beside, panel: item.panel
        )
        .background(DesignColor.sheet)
        .frame(width: item.width, height: 700)
        let host = NSHostingView(
            rootView: view.environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
                .environment(\.locale, Locale(identifier: "en_GB")))
        host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(x: 0, y: 0, width: item.width, height: 700)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(100))
            host.layoutSubtreeIfNeeded()
        }
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let name = "\(item.name)-\(colorScheme == .dark ? "dark" : "light").png"
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appending(path: name))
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
            let samples = 8000
            var data = Data("RIFF".utf8)
            func put(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
            func put16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
            put(UInt32(36 + samples * 2))
            data.append(Data("WAVEfmt ".utf8))
            put(16)
            put16(1)
            put16(1)
            put(8000)
            put(16000)
            put16(2)
            put16(16)
            data.append(Data("data".utf8))
            put(UInt32(samples * 2))
            data.append(Data(count: samples * 2))
            try data.write(to: url)
        default:
            try Data("<html><body><h1>Sintra by train</h1><p>A saved page.</p></body></html>".utf8).write(to: url)
        }
        return url
    }
}

private struct ItemPageHarness: View {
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
        ItemPageView(watcher: watcher, context: context, besideList: beside, panelShown: $panel)
    }
}
