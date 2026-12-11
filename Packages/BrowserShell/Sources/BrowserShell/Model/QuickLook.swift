import Foundation
import Observation
import SwiftUI

/// What Quick Look shows over a window: the file of one item, which follows the list's selection while it shows.
///
/// The list's own key handling moves the selection, whether a key reaches the list or the panel, and the preview reads
/// the file of the item the selection ends at. Nothing reads more of the list than that one row.
@MainActor
@Observable
final class QuickLook {
    /// The item Quick Look shows, and its file, or `nil` for an item with no file or one that could not be read.
    struct Preview: Equatable {
        let itemID: String
        let title: String
        let url: URL?
    }

    /// What Quick Look needs from the window it is over.
    struct Window {
        /// The item the list's selection ends at, with its name, or `nil` while there is none.
        var cursorItem: @MainActor () -> (id: String, title: String)? = { nil }
        /// A copy of the item's file on this Mac, or `nil` when the item holds no file.
        var fileCopy: @MainActor (String) async throws -> URL? = { _ in nil }
        /// How the list lays out its rows, which says where each arrow goes.
        var grid: @MainActor () -> ListGrid = { .list }
        /// Acts on a key in the list as the list's own key handling does.
        var listKey: @MainActor (ListKeyAction) -> Void = { _ in }
        /// Says something to the person.
        var tell: @MainActor (String) -> Void = { _ in }
        /// Says something went wrong.
        var tellProblem: @MainActor (String) -> Void = { _ in }
    }

    private(set) var isShown = false
    private(set) var preview: Preview?
    /// How the list under the panel lays out its rows.
    var grid: ListGrid { window.grid() }
    @ObservationIgnored private let window: Window
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// How many times Quick Look has closed, so a read begun before a close never shows its file after it.
    @ObservationIgnored private var closings = 0

    init(window: Window = Window()) {
        self.window = window
    }

    /// Shows the file of the item `id`, then follows the selection; an item with no file says so and shows nothing.
    func open(_ id: String, title: String) async {
        guard await read(id, title: title), !Task.isCancelled else { return }
        isShown = true
        follow()
    }

    /// Closes Quick Look, and leaves the selection where it is.
    func close() {
        closings += 1
        following?.cancel()
        following = nil
        reading?.cancel()
        reading = nil
        isShown = false
        preview = nil
    }

    /// Acts on a key pressed while the panel holds the keyboard, and returns whether Quick Look used it.
    ///
    /// The arrows and the page keys move the list's selection, and the preview follows it. Space and Escape close Quick
    /// Look and leave the selection where it ended.
    func press(_ action: ListKeyAction?) -> Bool {
        guard let action else { return false }
        switch action {
        case .move, .nothing:
            window.listKey(action)
            return true
        case .quickLook, .clearSelection:
            close()
            return true
        default:
            return false
        }
    }

    /// Reads the file of the item the selection ends at each time that item changes, while Quick Look shows.
    private func follow() {
        following?.cancel()
        let items = Observations { @MainActor [weak self] in
            self?.window.cursorItem().map { Followed(id: $0.id, title: $0.title) }
        }
        following = Task { [weak self] in
            for await item in items {
                guard let self, !Task.isCancelled else { return }
                // A selection cleared, or a row gone from the list, leaves the preview as it is.
                guard let item, item.id != self.preview?.itemID else { continue }
                self.reading?.cancel()
                self.reading = Task { [weak self] in _ = await self?.read(item.id, title: item.title) }
            }
        }
    }

    private struct Followed: Equatable, Sendable {
        let id: String
        let title: String
    }

    /// Reads the file of `id` into the preview, and returns whether the item holds one.
    @discardableResult
    private func read(_ id: String, title: String) async -> Bool {
        let closings = closings
        do {
            let url = try await window.fileCopy(id)
            guard !Task.isCancelled, closings == self.closings else { return false }
            if url == nil { window.tell(Words.noFile.string) }
            if url != nil || isShown { preview = Preview(itemID: id, title: title, url: url) }
            return url != nil
        } catch {
            guard !Task.isCancelled, closings == self.closings else { return false }
            window.tellProblem(Words.couldNotShowFile.string)
            if isShown { preview = Preview(itemID: id, title: title, url: nil) }
            return false
        }
    }
}
