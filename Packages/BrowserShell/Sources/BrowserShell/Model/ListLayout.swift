import BrowserCore
import Foundation

/// A column a list can show after the name.
public enum ListColumn: String, Hashable, Sendable, Codable, CaseIterable {
    case type
    case source
    case tier
}

/// How the lists of one Marfa are laid out: their columns, their labels and whether rows are grouped by day.
///
/// It is the person's choice for every list of the Marfa, kept between launches.
struct ListLayout: Equatable, Codable {
    var columns: [ListColumn] = ListColumn.allCases
    var showsColumnLabels = false
    var groupsByDay = true

    static func key(_ instanceID: String) -> String { "shell.layout.\(instanceID)" }

    static func read(_ instanceID: String, from defaults: UserDefaults) -> ListLayout {
        guard let data = defaults.data(forKey: key(instanceID)),
            let layout = try? JSONDecoder().decode(ListLayout.self, from: data)
        else { return ListLayout() }
        return layout
    }

    func write(_ instanceID: String, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key(instanceID))
    }

    func shows(_ column: ListColumn) -> Bool { columns.contains(column) }

    /// The columns with `column` shown or hidden, in their fixed order.
    func toggling(_ column: ListColumn) -> ListLayout {
        var changed = self
        let shown = Set(columns).symmetricDifference([column])
        changed.columns = ListColumn.allCases.filter(shown.contains)
        return changed
    }
}

/// The day a row falls in, for the headings of a list grouped by day.
///
/// Today and yesterday each have a heading, then each day of the week before, then Earlier for everything older. A list
/// in the order of its oldest first has the same headings.
enum DayGroup: Hashable {
    case today
    case yesterday
    case day(Date)
    case earlier

    /// The days before yesterday that each have a heading of their own.
    static let namedDays = 5

    init(_ date: Date, now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        switch days {
        case ...0: self = .today
        case 1: self = .yesterday
        case 2...(1 + Self.namedDays): self = .day(day)
        default: self = .earlier
        }
    }
}

extension ShellModel {
    /// The heading above the row at `index`, or `nil` when the row continues the group of the row above it.
    ///
    /// It reads only the row and the one above, which the list has read with it, so a long list stays fast. Until the
    /// row above is read, the row has no heading.
    func dayGroup(startingAt index: Int, in listing: any ItemListing) -> DayGroup? {
        guard groupsByDay, let order = listOrder, let row = listing.row(at: index) else { return nil }
        let date = groupDate(of: row, order: order)
        let group = DayGroup(date, now: now())
        guard index > 0 else { return group }
        guard let above = listing.row(at: index - 1) else { return nil }
        return DayGroup(groupDate(of: above, order: order), now: now()) == group ? nil : group
    }
}

extension ShellModel {
    /// Whether the list shown sits under the headings of its days: as the person chose, except in a collection, whose
    /// items sit under the one heading Items after the collections nested in it, and in the list of every collection,
    /// which sits under the heading All Collections after the recent ones.
    var groupsByDay: Bool {
        if case .collection = place { return false }
        if listsCollections { return false }
        return layout.groupsByDay
    }

    /// The date a row is grouped by: the date the list shows, and in the Bin when the item was deleted.
    private func groupDate(of row: ItemRow, order: SortChoice) -> Date {
        place == .bin ? row.updated : RowText.date(of: row, sort: order)
    }
}

/// A stretch of one gallery line that belongs to one day: its heading when it starts the day, and the cards after it.
struct GalleryRun: Equatable {
    var heading: DayGroup?
    /// Whether the heading is the list's first.
    var isFirst: Bool
    var indices: Range<Int>
    /// Whether a heading follows directly, so less room is left under the cards.
    var endsGroup: Bool
}

extension ShellModel {
    /// The cards of gallery line `line`, in runs that each begin under their day's heading.
    ///
    /// A line holds `columns` rows at fixed places, so which rows a line holds does not depend on the rows above it.
    /// A day that starts part way along a line therefore starts a new run with its heading, which is shorter than a
    /// full line. A row not yet read draws no heading, as in the list.
    func galleryRuns(line: Int, columns: Int, in listing: any ItemListing) -> [GalleryRun] {
        let start = line * columns
        let end = min(start + columns, listing.count)
        guard start < end else { return [] }
        var runs: [GalleryRun] = []
        for index in start..<end {
            if let group = dayGroup(startingAt: index, in: listing) {
                runs.append(
                    GalleryRun(heading: group, isFirst: index == 0, indices: index..<(index + 1), endsGroup: false))
            } else if var last = runs.popLast() {
                last.indices = last.indices.lowerBound..<(index + 1)
                runs.append(last)
            } else {
                runs.append(GalleryRun(heading: nil, isFirst: false, indices: index..<(index + 1), endsGroup: false))
            }
        }
        for position in runs.indices {
            runs[position].endsGroup =
                position + 1 < runs.count
                || (end < listing.count && dayGroup(startingAt: end, in: listing) != nil)
        }
        return runs
    }
}
