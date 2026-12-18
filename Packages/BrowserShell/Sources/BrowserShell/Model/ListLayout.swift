import BrowserCore
import Foundation

/// A column a list can show after the name.
enum ListColumn: String, Hashable, Sendable, Codable, CaseIterable {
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

extension PageModel {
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

extension PageModel {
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

/// How a list's items sit in lines: one to a line in a list, and in the gallery as many as a line holds, with each day
/// starting a line of its own, filled from the left.
///
/// It knows only the days the list has read where they start, so it reads no row. A day found later adds a line where
/// it starts. Every question is answered from the starts alone, so a list of any length costs the same.
struct ListLines: Equatable {
    /// How many items the list holds.
    let count: Int
    /// How many items a line holds.
    let columns: Int
    /// Where each day after the first starts, in order.
    let starts: [Int]

    init(count: Int, columns: Int, starts: some Sequence<Int> = []) {
        self.count = count
        self.columns = max(1, columns)
        self.starts = Set(starts.filter { $0 > 0 && $0 < count }).sorted()
    }

    /// Where each day starts and how many lines the days before it take: the first is the list's first item, and the
    /// last is the end of the list.
    private var days: [(start: Int, lines: Int)] {
        let edges = [0] + starts + [count]
        var lines = 0
        var days: [(start: Int, lines: Int)] = []
        for (start, end) in zip(edges, edges.dropFirst()) {
            days.append((start, lines))
            lines += (end - start + columns - 1) / columns
        }
        days.append((count, lines))
        return days
    }

    var lineCount: Int { days.last?.lines ?? 0 }

    /// The items of `line`, which are none past the last line.
    func items(ofLine line: Int) -> Range<Int> {
        let days = days
        guard line >= 0, let day = days.indices.dropLast().last(where: { days[$0].lines <= line }),
            line < days[day + 1].lines
        else { return count..<count }
        let lower = days[day].start + (line - days[day].lines) * columns
        return lower..<min(lower + columns, days[day + 1].start)
    }

    /// The line `index` sits in.
    func line(of index: Int) -> Int {
        let days = days
        guard let day = days.indices.dropLast().last(where: { days[$0].start <= index }) else { return 0 }
        return days[day].lines + (index - days[day].start) / columns
    }

    /// The item `lines` lines below `index`, or above when `lines` is negative.
    ///
    /// It is in the same place along its line, or the last of a shorter line. Past the first or the last line, it goes
    /// only as far as that line.
    func item(_ lines: Int, linesFrom index: Int) -> Int {
        let line = line(of: index)
        let along = index - items(ofLine: line).lowerBound
        let reached = items(ofLine: min(max(line + lines, 0), lineCount - 1))
        guard !reached.isEmpty else { return index }
        return min(reached.lowerBound + along, reached.upperBound - 1)
    }
}

extension PageModel {
    /// How the list shown sits in lines laid out as `grid`, from the days it has found where they start.
    func lines(_ grid: ListGrid) -> ListLines {
        guard let listing else { return ListLines(count: 0, columns: grid.columns) }
        guard grid.columns > 1, groupsByDay else { return ListLines(count: listing.count, columns: grid.columns) }
        // A start is kept only while the item found there still is, which reads no row.
        let starts = dayStarts.compactMap { index, id in listing.id(at: index) == id ? index : nil }
        return ListLines(count: listing.count, columns: grid.columns, starts: starts)
    }

    /// The first item after the first of `items` that starts a day, which the lines do not yet start a line at, or `nil`
    /// when there is none or its row is not read.
    func unfoundDayStart(in items: Range<Int>) -> Int? {
        guard let listing else { return nil }
        return items.dropFirst().first { dayGroup(startingAt: $0, in: listing) != nil }
    }
}
