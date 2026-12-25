import BrowserCore
import Foundation
import Marfa
import Observation

/// The dates the Marfa gives for deleting the Bin's items for good, read a page of rows at a time.
///
/// The dates follow the Bin's list and the retention setting, so the page forgets them with either.
@MainActor
@Observable
final class BinDates {
    /// An item and when it was deleted, so one restored and binned again never takes the date it had before.
    ///
    /// Its version says nothing here: going to the Bin and coming back leave it as it is.
    private struct Entry: Hashable {
        let id: String
        // periphery:ignore - Hashable compares it, which tells an item binned again from the one before.
        let deleted: Date
    }

    /// Why nothing more is asked after a request that failed.
    private enum Pause {
        /// The Marfa could not answer, and may once the list has read again, or the connection is lost or comes back.
        ///
        /// The tries to connect in between lift nothing, so an outage costs one more request at most.
        case untilTheListReads
        /// The Marfa refused, or is too old to know the question.
        case forTheVisit
    }

    /// How many rows are in a page, which is the most a request asks for.
    static let pageSize = 50

    private var dates: [Entry: Date] = [:]
    /// The items asked for whose request has not failed, with a date or without one.
    @ObservationIgnored private var asked: Set<Entry> = []
    /// The items of the pages around the screen, as last seen.
    @ObservationIgnored private var wanted: [Entry] = []
    @ObservationIgnored private var pause: Pause?
    /// The requests under way, one at a time, until every wanted item is asked for.
    @ObservationIgnored private(set) var reading: Task<Void, Never>?

    /// The date the Marfa gave the item the Bin shows as `row`, or `nil` where it has given none.
    func date(of row: ItemRow) -> Date? { dates[Entry(id: row.id, deleted: row.updated)] }

    /// Asks `settings` for the dates of the rows of `listing` in the pages that `window` touches, except those asked
    /// for before.
    func read(_ window: Range<Int>, of listing: any ItemListing, from settings: any BinSettings) {
        let size = Self.pageSize
        let pages = window.lowerBound / size * size..<min(listing.count, (window.upperBound + size - 1) / size * size)
        wanted = pages.compactMap { index in
            guard let id = listing.id(at: index), let deleted = listing.updated(at: index) else { return nil }
            return Entry(id: id, deleted: deleted)
        }
        guard reading == nil else { return }
        reading = Task { await askForWanted(from: settings) }
    }

    /// Drops the dates of the items `listing` holds no more: one deleted for good that comes back from a backup has the
    /// deleted date it had and a later date to go.
    ///
    /// Also lifts ``Pause/untilTheListReads``, unless the list's own read failed.
    func keep(in listing: any ItemListing) {
        if pause == .untilTheListReads, listing.error == nil { pause = nil }
        let held = Set((0..<listing.count).compactMap(listing.id(at:)))
        for entry in asked where !held.contains(entry.id) {
            asked.remove(entry)
            dates[entry] = nil
        }
    }

    /// Forgets every date and what was asked, and lets go of a request under way.
    func forget() {
        reading?.cancel()
        reading = nil
        dates = [:]
        asked = []
        wanted = []
        pause = nil
    }

    /// Asks for the wanted items a page at a time until none is left to ask for.
    ///
    /// Only ``forget()`` cancels it, and what this holds is then for the next read, so it touches nothing more.
    private func askForWanted(from settings: any BinSettings) async {
        while !Task.isCancelled {
            // The rows wanted now, so a scroll skips the ones it has passed.
            let page = Array(wanted.lazy.filter { !self.asked.contains($0) }.prefix(Self.pageSize))
            guard pause == nil, !page.isEmpty else {
                reading = nil
                return
            }
            asked.formUnion(page)
            do {
                let given = try await settings.binDeletionDates(of: page.map(\.id))
                guard !Task.isCancelled else { return }
                for entry in page where asked.contains(entry) { dates[entry] = given[entry.id] }
            } catch {
                guard !Task.isCancelled else { return }
                asked.subtract(page)
                pause = (error as? MarfaError)?.isTransient == true ? .untilTheListReads : .forTheVisit
            }
        }
    }
}
