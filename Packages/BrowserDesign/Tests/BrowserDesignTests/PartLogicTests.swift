import AppKit
import SwiftUI
import TestSupport
import Testing

@testable import BrowserDesign

@MainActor @Suite struct PartLogicTests {
    @Test func aTextButtonIsAtLeastEightyWide() {
        #expect(PartSize.textButtonMinimum == 80)
    }

    @Test func theMarfasCodeSpansLoseTheirBackticksAndTakeTheCodeFont() {
        let styled = MarfaWords.styled("Set `backup_path` with `PATCH /config`. A ` alone stays.")
        #expect(String(styled.characters) == "Set backup_path with PATCH /config. A ` alone stays.")
        let code = styled.runs.filter { $0.inlinePresentationIntent == .code }
            .map { String(styled[$0.range].characters) }
        #expect(code == ["backup_path", "PATCH /config"])
        #expect(String(MarfaWords.styled("No code here.").characters) == "No code here.")
    }

    @Test func aShortcutIsWrittenAsTheMenuWritesIt() {
        #expect(ShortcutKeys("c", [.option, .shift, .command]).glyphs == "⌥⇧⌘C")
        #expect(ShortcutKeys("\u{F701}", .command).glyphs == "⌘↓")
        #expect(ShortcutKeys("\u{F708}").glyphs == "F5")
        #expect(ShortcutKeys("\u{F70F}", .control).glyphs == "⌃F12")
        #expect(ShortcutKeys(" ", .control).glyphs == "⌃Space")
    }

    @Test func aMomentSaysTodayAndYesterdayAndTheYearOnlyOfAnotherYear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let british = Locale(identifier: "en_GB")
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: .now))
        #expect(Words.moment(.now, calendar: calendar, locale: british).hasPrefix("today at "))
        #expect(Words.moment(yesterday, calendar: calendar, locale: british).hasPrefix("yesterday at "))
        let now = try #require(calendar.date(from: DateComponents(year: 2030, month: 7, day: 1, hour: 12)))
        let june = try #require(calendar.date(from: DateComponents(year: 2030, month: 6, day: 1, hour: 10)))
        let earlier = try #require(
            calendar.date(from: DateComponents(year: 2029, month: 12, day: 2, hour: 10, minute: 2)))
        #expect(Words.moment(june, now: now, calendar: calendar, locale: british) == "1 June at 10:00")
        #expect(Words.moment(earlier, now: now, calendar: calendar, locale: british) == "2 December 2029 at 10:02")
    }

    @Test func theFilterEditorAsksAllOrAnyFromTwoConditions() {
        #expect(!FilterEditor<Condition, EmptyView>.showsMatch(count: 1))
        #expect(FilterEditor<Condition, EmptyView>.showsMatch(count: 2))
    }

    @Test func theOnlyConditionCanBeRemovedInASheetButNotInAPopover() {
        #expect(!FilterEditor<Condition, EmptyView>.canRemove(count: 1, in: .popover))
        #expect(FilterEditor<Condition, EmptyView>.canRemove(count: 2, in: .popover))
        #expect(FilterEditor<Condition, EmptyView>.canRemove(count: 1, in: .sheet))
    }

    @Test func aViewTakesTenConditionsAtMost() {
        #expect(FilterEditor<Condition, EmptyView>.canAdd(count: 9))
        #expect(!FilterEditor<Condition, EmptyView>.canAdd(count: 10))
        #expect(!FilterEditor<Condition, EmptyView>.canAdd(count: 9, limit: 9))
    }

    @Test func arrowsMoveBetweenTypeTabsAndStopAtTheEnds() {
        let ids = ["all", "notes", "files"]
        #expect(TypeTabs.neighbour(of: "all", in: ids, by: 1) == "notes")
        #expect(TypeTabs.neighbour(of: "files", in: ids, by: -1) == "notes")
        #expect(TypeTabs.neighbour(of: "all", in: ids, by: -1) == nil)
        #expect(TypeTabs.neighbour(of: "files", in: ids, by: 1) == nil)
        #expect(TypeTabs.neighbour(of: "gone", in: ids, by: 1) == nil)
    }

    @Test func theTabsThatFitShowAndTheRestGoBehindMore() {
        let widths: [CGFloat] = [50, 100, 100, 100, 100]
        #expect(TypeTabs.fitting(widths: widths, selected: 0, available: 600, more: 28) == [0, 1, 2, 3, 4])
        #expect(TypeTabs.fitting(widths: widths, selected: 0, available: 300, more: 28) == [0, 1, 2])
        // A selected type that does not fit takes the last place, and the first tab never goes.
        #expect(TypeTabs.fitting(widths: widths, selected: 4, available: 300, more: 28) == [0, 1, 4])
        #expect(TypeTabs.fitting(widths: widths, selected: 0, available: 10, more: 28) == [0])
    }

    @Test func theTagPickerGivesItsTagsTheirOwnHeightUpToTheMost() {
        let tags = (0..<3).map { TagPickerRow(id: "t\($0)", kind: .tag(name: "t\($0)", count: nil, mark: .off)) }
        #expect(TagPicker.rowsHeight([]) == 0)
        #expect(TagPicker.rowsHeight(tags) == 3 * RowHeight.small)
        #expect(!TagPicker.scrolls(tags))
        let many = (0..<40).map { TagPickerRow(id: "m\($0)", kind: .tag(name: "m", count: nil, mark: .off)) }
        #expect(TagPicker.rowsHeight(many) == PartSize.tagPickerRows)
        #expect(TagPicker.scrolls(many))
    }

    /// Show All Tags and the new tag sit under the tags, outside their scrolling, so many tags never hide them.
    @Test func theTagPickersActionsSitOutsideItsScrollingTags() {
        #expect(TagPicker.isFooter(TagPickerRow(id: "all", kind: .showAll)))
        #expect(TagPicker.isFooter(TagPickerRow(id: "new", kind: .new(name: "x"))))
        #expect(!TagPicker.isFooter(TagPickerRow(id: "t", kind: .tag(name: "t", count: nil, mark: .off))))
        let many = (0..<40).map { TagPickerRow(id: "m\($0)", kind: .tag(name: "m", count: nil, mark: .off)) }
        let showAll = TagPickerRow(id: "all", kind: .showAll)
        let picker = TagPicker(
            placeholder: Text(verbatim: "Search"), query: .constant(""), rows: many + [showAll], highlighted: nil,
            newWords: { Text(verbatim: "Add \($0)") }, showAllWords: Text(verbatim: "All"), onChoose: { _ in },
            onMove: { _ in }, onReturn: {})
        let bare = TagPicker(
            placeholder: Text(verbatim: "Search"), query: .constant(""), rows: many, highlighted: nil,
            newWords: { Text(verbatim: "Add \($0)") }, showAllWords: Text(verbatim: "All"), onChoose: { _ in },
            onMove: { _ in }, onReturn: {})
        let offered = CGSize(width: PartSize.tagPicker, height: 0)
        let withFooter = NSHostingController(rootView: picker).sizeThatFits(in: offered).height
        let withoutFooter = NSHostingController(rootView: bare).sizeThatFits(in: offered).height
        #expect(withFooter >= withoutFooter + RowHeight.small)
    }

    @Test func theTagPickerSizedByItsContentShowsItsRows() {
        let rows = [
            TagPickerRow(id: "a", kind: .tag(name: "travel", count: 3, mark: .off)),
            TagPickerRow(id: "new", kind: .new(name: "azulejos")),
        ]
        let picker = TagPicker(
            placeholder: Text(verbatim: "Search"), query: .constant("azulejos"), rows: rows, highlighted: nil,
            newWords: { Text(verbatim: "Add \($0)") }, showAllWords: Text(verbatim: "All"), onChoose: { _ in },
            onMove: { _ in }, onReturn: {})
        let bare = TagPicker(
            placeholder: Text(verbatim: "Search"), query: .constant(""), rows: [], highlighted: nil,
            newWords: { Text(verbatim: "Add \($0)") }, showAllWords: Text(verbatim: "All"), onChoose: { _ in },
            onMove: { _ in }, onReturn: {})
        // A popover asks for the least height its content takes, so the content is measured with no height offered.
        let offered = CGSize(width: PartSize.tagPicker, height: 0)
        let withRows = NSHostingController(rootView: picker).sizeThatFits(in: offered).height
        let withoutRows = NSHostingController(rootView: bare).sizeThatFits(in: offered).height
        #expect(withRows >= withoutRows + 2 * RowHeight.small)
    }

    @Test func everyOperatorIsAWordAndNeverASymbol() {
        for filterOperator in FilterOperator.allCases {
            let name = filterOperator.name.string
            #expect(name.first?.isLetter == true, "\(name) is not a word")
        }
    }

    @Test func theStatusPopoverListsFiveChangesThenCountsTheRest() {
        #expect(StatusPopover.shown(of: 3) == (shown: 3, more: 0))
        #expect(StatusPopover.shown(of: 5) == (shown: 5, more: 0))
        #expect(StatusPopover.shown(of: 7) == (shown: 5, more: 2))
        #expect(StatusPopover.shown(of: 0) == (shown: 0, more: 0))
    }

    @Test func aRowsStateWinsOverThePointer() {
        #expect(RowHighlight.none.fill(isHovered: false) == .clear)
        #expect(RowHighlight.none.fill(isHovered: true) == .hover)
        #expect(RowHighlight.selected.fill(isHovered: true) == .selection)
        #expect(RowHighlight.current.fill(isHovered: true) == .current)
        #expect(RowHighlight.current.fill(isHovered: false) == .current)
    }

    private struct Condition: Identifiable {
        var id: Int
    }

    @Test func theWaveformFitsAsManyBarsAsTheWidthHoldsAndTakesTheLoudestOfEach() {
        // 3 wide and 2 apart: ten bars take 48, an eleventh needs 53.
        #expect(Waveform.bars(Array(repeating: 0.5, count: 40), fitting: 48).count == 10)
        #expect(Waveform.bars(Array(repeating: 0.5, count: 40), fitting: 52).count == 10)
        #expect(Waveform.bars(Array(repeating: 0.5, count: 40), fitting: 53).count == 11)
        #expect(Waveform.bars([0.1, 0.9, 0.2, 0.3], fitting: 8) == [0.9, 0.3])
        #expect(Waveform.bars([], fitting: 100).isEmpty)
        #expect(Waveform.bars([0.5], fitting: 3).count == 1)
    }

    @Test func theWaveformPlaysAsManyBarsAsTheRecordingHasPlayed() {
        #expect(Waveform.playedCount(of: 100, played: 0.38) == 38)
        #expect(Waveform.playedCount(of: 100, played: -1) == 0)
        #expect(Waveform.playedCount(of: 100, played: 2) == 100)
    }

    @Test func aBarMenuValueKeepsTheWidthOfItsWidestValue() {
        let names = ["Body", "Title", "Heading", "Subheading"]
        let widths = names.map { name in
            NSHostingController(
                rootView: BarMenuValue(
                    Text(verbatim: name), values: names.map { Text(verbatim: $0) }, name: Text(verbatim: "Style")
                ) { EmptyView() }
            ).sizeThatFits(in: CGSize(width: 1_000, height: 100)).width
        }
        #expect(Set(widths).count == 1)
    }

    @Test func aBarMenuValuesChevronsFollowItsWords() throws {
        let names = ["Body", "Title", "Heading", "Subheading"]
        func drawn(_ name: String) throws -> (width: CGFloat, inkEnd: CGFloat) {
            let host = OffscreenHost(
                BarMenuValue(
                    Text(verbatim: name), values: names.map { Text(verbatim: $0) }, name: Text(verbatim: "Style")
                ) { EmptyView() }, in: .light)
            let bitmap = try host.bitmap()
            let scale = CGFloat(bitmap.pixelsWide) / host.view.bounds.width
            var inkEnd = 0
            for x in 0..<bitmap.pixelsWide {
                for y in 0..<bitmap.pixelsHigh where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
                    inkEnd = x + 1
                    break
                }
            }
            return (host.view.bounds.width, CGFloat(inkEnd) / scale)
        }
        func labelWidth(_ name: String) -> CGFloat {
            NSHostingController(rootView: BarMenuValue<EmptyView>.label(Text(verbatim: name)))
                .sizeThatFits(in: CGSize(width: 1_000, height: 100)).width
        }
        let short = try drawn("Body")
        let long = try drawn("Subheading")
        #expect(short.width == long.width)
        // The chevrons end where the words and chevrons of each value end, after the value's inset.
        #expect(abs(short.inkEnd - (Spacing.related + labelWidth("Body"))) <= 2)
        #expect(abs(long.inkEnd - (Spacing.related + labelWidth("Subheading"))) <= 2)
        #expect(long.inkEnd - short.inkEnd >= labelWidth("Subheading") - labelWidth("Body") - 2)
    }

    @Test(arguments: [11, 24] as [CGFloat])
    func anIconMenuIsAsTallAsItIsWide(textSize: CGFloat) {
        let host = NSHostingView(
            rootView: IconMenu(.display, .display) { Button("List", action: {}) }.interfaceTextSize(textSize))
        let size = host.fittingSize
        #expect(size.width > 0)
        #expect(size.height == size.width, "\(size) at \(textSize)")
    }
}

@MainActor
struct PageSearchFieldTests {
    /// A field drawn for words `points` high, as `PageSearchField` sizes it.
    private func field(_ points: CGFloat) -> (ScaledSearchField, ScaledSearchFieldCell) {
        let field = ScaledSearchField()
        field.controlSize = .extraLarge
        field.font = .systemFont(ofSize: points)
        let cell = field.cell as? ScaledSearchFieldCell
        cell?.magnifierPoints = points
        field.sizeToFit()
        field.frame.size.width = 300
        return (field, cell ?? ScaledSearchFieldCell())
    }

    private func searchField(in view: NSView) -> NSSearchField? {
        view as? NSSearchField ?? view.subviews.lazy.compactMap { searchField(in: $0) }.first
    }

    @Test func theMagnifierIsCentredDownTheFieldAndTheWordsStartAfterIt() throws {
        let (field, cell) = field(TextScale.points(TextStyle.baseSize, textSize: 24))
        #expect(field.cell === cell)
        let bounds = field.bounds
        let button = cell.searchButtonRect(forBounds: bounds)
        #expect(abs(button.midY - bounds.midY) < 0.5)
        #expect(cell.searchTextRect(forBounds: bounds).minX >= button.maxX)
    }

    @Test func theMagnifierGrowsWithTheWordsAndStaysThroughAControlSizeChange() throws {
        let small = try #require(field(TextStyle.baseSize).1.searchButtonCell?.image?.size.height)
        let (field, cell) = field(TextScale.points(TextStyle.baseSize, textSize: 24))
        field.controlSize = .regular
        field.controlSize = .extraLarge
        let large = try #require(cell.searchButtonCell?.image?.size.height)
        #expect(large > small * 1.5)
    }

    /// SwiftUI gives a hosted control the environment's control size, which the field's own words then outgrow.
    @Test func theFieldInAPageIsAsTallAsItsWordsNeed() throws {
        let host = OffscreenHost(
            VStack {
                PageSearchField(text: .constant(""), prompt: "Search").frame(width: 300)
            }
            .controlSize(.regular).interfaceTextSize(24), in: .light)
        let field = try #require(searchField(in: host.view))
        #expect(field.controlSize == .extraLarge)
        #expect(field.frame.height >= field.cell?.cellSize.height ?? .infinity)
        #expect(field.frame.height > 30)
    }
}
