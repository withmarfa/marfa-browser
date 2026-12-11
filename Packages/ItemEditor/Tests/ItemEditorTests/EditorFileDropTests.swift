import AppKit
import BrowserCore
import Foundation
import Testing
import WebKit

@testable import ItemEditor

/// Files dropped on the text: pictures go into it, and every other drop of files goes to the window's Add Files.
@MainActor
struct EditorFileDropTests {
    /// A drag of files over the web view, with no window and no pointer.
    @MainActor private final class Drag: NSObject, NSDraggingInfo {
        let draggingPasteboard: NSPasteboard
        init(_ files: [URL]) {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("EditorFileDropTests-\(UUID().uuidString)"))
            pasteboard.clearContents()
            pasteboard.writeObjects(files.map { $0 as NSURL })
            draggingPasteboard = pasteboard
        }

        func release() { draggingPasteboard.releaseGlobally() }

        var draggingDestinationWindow: NSWindow? { nil }
        var draggingSourceOperationMask: NSDragOperation { .copy }
        var draggingLocation: NSPoint { NSPoint(x: 10, y: 10) }
        var draggedImageLocation: NSPoint { .zero }
        var draggedImage: NSImage? { nil }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 1 }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 0
        func enumerateDraggingItems(
            options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
            classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
            using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {}
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func resetSpringLoading() {}
    }

    private func files(_ names: [String]) throws -> (folder: URL, files: [URL]) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "EditorFileDropTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = names.map { folder.appending(path: $0) }
        for file in files { try Data("x".utf8).write(to: file) }
        return (folder, files)
    }

    @Test func aDropWithAFileThatIsNotAPictureGoesToAddFiles() throws {
        let (folder, dropped) = try files(["Photo.png", "Notes.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let web = EditorWebKitView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: .init())
        var added: [URL] = []
        var placed: [URL] = []
        web.takesPictures = { true }
        web.dropPictures = { files, _ in placed = files }
        web.addFiles = DroppedFilesAction { files in
            added = files
            return true
        }

        let drag = Drag(dropped)
        defer { drag.release() }
        #expect(web.draggingEntered(drag) == .copy)
        #expect(web.prepareForDragOperation(drag))
        #expect(web.performDragOperation(drag))
        web.concludeDragOperation(drag)
        #expect(added.map(\.lastPathComponent) == ["Photo.png", "Notes.txt"])
        #expect(placed.isEmpty)
    }

    @Test func picturesGoInTheTextOnlyWhileItTakesThem() throws {
        let (folder, dropped) = try files(["Photo.png", "Scan.jpeg"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let web = EditorWebKitView(frame: .zero, configuration: .init())
        web.takesPictures = { true }
        #expect(web.fileDrop(for: dropped) == .pictures)
        web.addFiles = DroppedFilesAction { _ in true }
        #expect(web.fileDrop(for: dropped) == .pictures)
        web.takesPictures = { false }
        #expect(web.fileDrop(for: dropped) == .addFiles, "Source mode or a closing item takes no pictures.")
        web.addFiles = nil
        #expect(web.fileDrop(for: dropped) == .refused, "An item's own window takes no Add Files.")
    }
}
