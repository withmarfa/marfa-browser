import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import UniformTypeIdentifiers

/// The page of a place that is a list: its title or tabs, its filters, the rows or cards, and the selection bar.
struct ListPage: View {
    let model: ShellModel
    /// Whether the spinner showed while the list was read, so the list fades in; a quick read swaps with no fade.
    @State private var spinnerShown = false
    /// Whether the list is scrolled away from its top, where the filter button is out of sight.
    @State private var isScrolledAway = false
    /// How tall the selection bar is with the room under it, which the list keeps clear at its foot while the bar shows.
    @State private var selectionBarHeight: CGFloat = 0
    /// Where the list is scrolled to, and how far it is from its end.
    @State private var foot = ListFoot()
    /// Where the list was scrolled to when the bar went while the list was at its end, so it keeps the bar's room and
    /// does not move; `nil` once the room can go.
    @State private var barRoomKeptAt: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let listing = model.page.listing {
                ListContent(model: model, listing: listing, filtersShown: Bindable(model.page).filtersShown)
            } else {
                PageContainer {
                    unreadHeader
                } message: {
                    LoadingSpinner(onShow: { spinnerShown = true })
                }
            }
        }
        .transition(.opacity)
        .animation(spinnerShown ? Motion.animation(reduceMotion: reduceMotion) : nil, value: model.page.listing == nil)
        .onChange(of: model.page.listing == nil) { if !$1 { spinnerShown = false } }
        .onScrollGeometryChange(for: Bool.self) {
            $0.contentOffset.y + $0.contentInsets.top > 1
        } action: {
            isScrolledAway = $1
        }
        // The filter row moves the rows under it, whether the filter button or a filter being set shows it. It moves them
        // at once when the list is scrolled away, where only an accessibility action reaches the button: the lazy list
        // draws nothing when a jump to the top comes with a change of its height that is animated.
        .animation(
            isScrolledAway ? nil : Motion.animation(reduceMotion: reduceMotion),
            value: ListHeader.showsFilters(model: model, filtersShown: model.page.filtersShown)
        )
        // The selection bar floats over the list, which keeps no scroll edge effect under it, and the list's foot is as
        // far up as the bar reaches, so the last rows can scroll clear of it.
        .contentMargins(.bottom, keepsBarRoom ? selectionBarHeight : 0, for: .scrollContent)
        // Taking the bar's room from a list at its end would pull the rows down, so the room stays until the list is
        // scrolled up by at least that much.
        .onScrollGeometryChange(for: ListFoot.self) {
            ListFoot(
                offset: $0.contentOffset.y,
                below: $0.contentSize.height + $0.contentInsets.bottom - $0.contentOffset.y - $0.containerSize.height)
        } action: {
            foot = $1
            if let keptAt = barRoomKeptAt, foot.offset < keptAt - selectionBarHeight { barRoomKeptAt = nil }
        }
        .onChange(of: showsSelectionBar) { _, shows in
            barRoomKeptAt = !shows && foot.below < selectionBarHeight ? foot.offset : nil
        }
        .overlay(alignment: .bottom) {
            if showsSelectionBar {
                ListSelectionBar(model: model)
                    .padding(.bottom, Spacing.step16)
                    .frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        selectionBarHeight = $0
                    }
                    .transition(.motion(from: .bottom))
            }
        }
        .onChange(of: showsSelectionBar ? selectionBarHeight : 0, initial: true) { model.page.selectionBarCovers($1) }
        // The selection bar moves the list's foot, so the rows move with it.
        .motion(value: showsSelectionBar)
    }

    private var showsSelectionBar: Bool { !model.page.selection.isEmpty && model.page.listing != nil }

    /// Whether the list keeps room at its foot for the selection bar: while it shows, and at the list's end after it went.
    private var keepsBarRoom: Bool { showsSelectionBar || barRoomKeptAt != nil }

    /// What tops a place whose list is not made yet, which is a view whose query is still being read: the views' tabs,
    /// where they will be.
    @ViewBuilder private var unreadHeader: some View {
        if case .view(let id) = model.place, model.marfa.catalog.savedViews.contains(where: { $0.id == id }) {
            ViewRow(model: model, listing: nil)
        } else {
            PageTitle(Text(verbatim: WindowTitle.text(for: model)))
        }
    }
}

/// Where a list is scrolled to, and how far its end is below what shows.
private struct ListFoot: Equatable {
    var offset: CGFloat = 0
    var below: CGFloat = 0
}

/// The list, or what stands in its place while it is empty, loading or failed.
private struct ListContent: View {
    let model: ShellModel
    let listing: any ItemListing
    @Binding var filtersShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinnerShown = false

    var body: some View {
        let hasRows = listing.count > 0
        Group {
            if hasRows {
                switch model.page.display {
                case .list: ItemListView(model: model, listing: listing) { header }
                case .gallery: GalleryView(model: model, listing: listing) { header }
                }
            } else {
                PageContainer {
                    header
                } message: {
                    emptyState
                }
            }
        }
        // The rows fade in only after the spinner was shown. A list that changes place clears and fills at once, with no
        // fade, and Reduce Motion fades nothing.
        .transition(.opacity)
        .animation(spinnerShown ? Motion.animation(reduceMotion: reduceMotion) : nil, value: hasRows)
        .onChange(of: hasRows) { if $1 { spinnerShown = false } }
    }

    @ViewBuilder private var header: some View {
        ListHeader(model: model, listing: listing, filtersShown: $filtersShown)
        // The collections' cards read their pictures, so they are made only while the page is shown.
        if !model.isItemBesideList, !model.placeIsHidden {
            if case .collection(let id) = model.place {
                CollectionContents(model: model).id(id)
            } else if model.page.listsCollections, model.page.display == .list, listing.count > 0 {
                RecentCollectionsHeader(model: model)
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if let error = listing.error {
            EmptyState(
                Text(Words.couldNotReadList.string), reason: Text(verbatim: Words.reason(error)),
                actionTitle: Text(DesignWords.tryAgain), actionSymbol: nil,
                onAction: { Task { await listing.refresh() } })
        } else if listing.isLoading || listing.completeness == .partial {
            LoadingSpinner(onShow: { spinnerShown = true })
        } else if model.page.listsCollections, !model.page.narrowing.isNarrowed {
            if model.page.narrowing.archived == .only {
                EmptyState(Text(Words.noArchivedCollections.string))
            } else {
                EmptyState(
                    Text(Words.noCollections.string), detail: Text(Words.noCollectionsHint.string),
                    actionTitle: Text(Words.newCollection.string), onAction: { model.perform(.newCollection) })
            }
        } else if model.marfa.isEmptyMarfa {
            EmptyMarfaView(model: model)
        } else if model.page.narrowing.isNarrowed {
            EmptyState(
                Text(Words.nothingMatches.string), detail: Text(Words.nothingMatchesHint.string),
                actionTitle: Text(Words.clearNarrowing.string), actionSymbol: nil,
                onAction: { model.page.setNarrowing(model.page.narrowing.cleared) })
        } else if model.place == .bin {
            EmptyState(Text(Words.emptyPlace(.bin)))
        } else {
            EmptyState(
                Text(DesignWords.emptyListTitle), detail: Text(DesignWords.emptyListDetail),
                actionTitle: Text(DesignWords.newItem), onAction: { model.newItem() })
        }
    }
}

/// What tops a list: its title or its tabs, then its filters while they show.
struct ListHeader: View {
    let model: ShellModel
    let listing: any ItemListing
    @Binding var filtersShown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top
            if showsFilters {
                ListFilterRow(model: model).transition(.motion(from: .top))
            }
        }
    }

    /// Whether the filter row shows: where the place can be filtered, while the button shows it or a filter is set.
    @MainActor static func showsFilters(model: ShellModel, filtersShown: Bool) -> Bool {
        canFilter(model.place) && (filtersShown || model.page.narrowing.hasFilters)
    }

    private static func canFilter(_ place: Place) -> Bool {
        if case .view = place { return false }
        return place != .bin
    }

    private var canFilter: Bool { Self.canFilter(model.place) }

    private var showsFilters: Bool { Self.showsFilters(model: model, filtersShown: filtersShown) }

    /// The items the place holds, or `nil` while the list has not read to its end, which shows no number.
    private var count: Text? { listing.total.map { Text($0, format: .number) } }

    /// The Bin's rule, under its title, once the Marfa has said how long it keeps an item and that items expire.
    private var binRule: Text? {
        guard BinExpiry.shows(model.page.binRetentionDays), let days = model.page.binRetentionDays else { return nil }
        return Text(DesignWords.binKeeps(days: days))
    }

    private func toggleFilters() { filtersShown = !showsFilters }

    @ViewBuilder private var top: some View {
        if ListHeaderRules.foldsToTitle(model.place, besideItem: model.isItemBesideList) {
            foldedTop
        } else {
            tabbedTop
        }
    }

    /// The header of a list folded beside an item: its compact title with its count, and the filter button.
    ///
    /// A collection and a type carry their icon and a chevron that goes up to the list of its kind.
    @ViewBuilder private var foldedTop: some View {
        let title = Text(verbatim: foldedName)
        FoldedHeading(
            title: title, count: count, type: foldedType, names: model.marfa.catalog.typeNames,
            filterIsOn: showsFilters,
            canFilter: canFilter, onUp: goUp, onFilter: toggleFilters)
    }

    /// Goes up to the list of the place's kind, or is nil where the place has no parent.
    private var goUp: (@MainActor () -> Void)? {
        guard let parent = ListHeaderRules.parent(of: model.place) else { return nil }
        return { model.go(to: parent) }
    }

    /// The name of the place, which for a collection is the collection's own name.
    private var foldedName: String {
        if case .collection = model.place, let name = model.page.placeItem?.row(at: 0).map(RowText.name),
            !name.isEmpty
        {
            return name
        }
        return WindowTitle.text(for: model)
    }

    /// The item type whose icon leads a folded heading.
    private var foldedType: String {
        if case .type(let id) = model.place { return id }
        return BarPlace.collectionType
    }

    @ViewBuilder private var tabbedTop: some View {
        switch model.place {
        case .allItems:
            TypeRow(model: model, listing: listing, filterIsOn: showsFilters, onFilter: toggleFilters)
        case .library, .feed, .tag:
            PageTitle(Text(verbatim: WindowTitle.text(for: model)), count: count)
            TypeRow(model: model, listing: listing, filterIsOn: showsFilters, onFilter: toggleFilters)
        case .view:
            ViewRow(model: model, listing: listing)
        case .bin:
            PageTitle(Text(DesignWords.bin), count: count, detail: binRule) {
                if listing.count > 0 {
                    CommandButton(command: .emptyBin, .plain, isSmall: true, minimumWidth: 0) {
                        model.deletes.requestEmptyBin()
                    }
                    .disabled(!model.isEnabled(.emptyBin))
                }
            }
            .task { await model.page.readBinRetention() }
        case .collection(let id):
            CollectionHeading(
                Text(verbatim: model.page.placeItem?.row(at: 0).map(RowText.name) ?? ""),
                count: ListHeaderRules.collectionCount(total: listing.total).map { Text(verbatim: $0) },
                description: model.page.placeItem?.row(at: 0)?.preview.map { Text(verbatim: $0) },
                isFavourite: model.marfa.isFavourite(id), filterIsOn: showsFilters,
                onOpenParent: { model.go(to: .type(BarPlace.collectionType)) },
                onFavourite: {
                    let isOn = !model.marfa.isFavourite(id)
                    Task { await model.setFavourite(isOn, of: id) }
                },
                onFilter: toggleFilters,
                icon: {
                    ItemTypeIcon(
                        type: BarPlace.collectionType, names: model.marfa.catalog.typeNames, size: PartSize.titleIcon)
                },
                menu: {
                    CommandItem(.copyLink) {
                        if let link = model.shareLink(of: id) { Pasteboard.copy(link.absoluteString) }
                    }
                    CommandItem(.moveToBin) { model.deletes.requestMoveToBin([id]) }
                })
        default:
            PageTitle(Text(verbatim: WindowTitle.text(for: model)), count: count) {
                if canFilter { IconButton(.filter, .filter, isOn: showsFilters, action: toggleFilters) }
            }
        }
    }
}

/// A folded list's heading: its name and count, then Filter.
///
/// A collection and a type also carry their icon and a chevron that goes up; a list with no parent has only its name.
private struct FoldedHeading: View {
    let title: Text
    let count: Text?
    let type: String
    let names: TypeNames
    let filterIsOn: Bool
    let canFilter: Bool
    let onUp: (@MainActor () -> Void)?
    let onFilter: @MainActor () -> Void

    @ViewBuilder private var name: some View {
        title.textStyle(.headline).lineLimit(1).truncationMode(.tail)
        if let count {
            count.textStyle(.body).monospacedDigit().foregroundStyle(DesignColor.textSecondary).fixedSize()
        }
    }

    var body: some View {
        HStack(spacing: Spacing.related) {
            if let onUp {
                Button(action: onUp) {
                    HStack(spacing: Spacing.step6) {
                        ItemTypeIcon(type: type, names: names, size: PartSize.icon)
                        name
                        SymbolIcon(.chevronDown, size: IconSize.crumbChevron).foregroundStyle(DesignColor.textTertiary)
                    }
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: Spacing.step6) { name }
            }
            Spacer(minLength: Spacing.step8)
            if canFilter { IconButton(.filter, .filter, isOn: filterIsOn, action: onFilter) }
        }
        .foregroundStyle(DesignColor.text)
        .padding(.top, Spacing.step24)
        .padding(.leading, Spacing.textEdge)
        .padding(.bottom, Spacing.step12)
        .scaledFrame(minHeight: PartSize.titleRow, alignment: .center)
    }
}

/// The type tabs above a list: All, then each type, with the types that do not fit behind More.
private struct TypeRow: View {
    static let all = "all"

    let model: ShellModel
    let listing: any ItemListing
    let filterIsOn: Bool
    let onFilter: @MainActor () -> Void

    var body: some View {
        let types = model.marfa.catalog.types.filter { $0.id != BarPlace.collectionType }
        let counts = model.page.tabCounts.byType(in: model.marfa.catalog.types)
        let chosen = model.page.narrowing.types.first
        let tabTypes = ListHeaderRules.typeTabs(
            types, itemCount: listing.count, isNarrowed: model.page.narrowing.isNarrowed, counts: counts,
            chosen: chosen)
        // While the Marfa cannot count, the tab shown still has the count of the list the copy holds.
        let allCount = ListHeaderRules.allCount(
            counted: model.page.tabCounts.total, chosen: chosen, total: listing.total)
        let tabs =
            [TypeTab(id: Self.all, name: DesignWords.allTab.string, count: allCount)]
            + tabTypes.map { type in
                TypeTab(
                    id: type.id, name: type.plural,
                    count: ListHeaderRules.typeCount(
                        of: type.id, counts: counts, chosen: chosen, total: listing.total))
            }
        TypeTabs(tabs, selection: selection, filterIsOn: filterIsOn, onFilter: onFilter)
            .task(id: CountKey(query: model.page.typeCountQuery, items: model.marfa.overview.count)) {
                await readCounts()
            }
    }

    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    private struct CountKey: Equatable {
        let query: ItemQuery?
        let items: Int
    }

    /// Reads the counts after a short wait, so a run of changes asks once.
    private func readCounts() async {
        guard let query = model.page.typeCountQuery, model.page.tabCounts !== model.marfa.typeCounts else { return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        await model.page.typeCounts.load(query, from: model.backend)
    }

    private var selection: Binding<String> {
        Binding(
            get: { model.page.narrowing.types.first ?? Self.all },
            set: { chosen in
                var changed = model.page.narrowing
                changed.choose(type: chosen == Self.all ? nil : chosen)
                model.page.setNarrowing(changed)
            })
    }
}

/// Views while the Marfa has no saved view: what a view is and how to make one.
struct NoViewsPage: View {
    let model: ShellModel

    var body: some View {
        PageContainer {
            PageTitle(Text(DesignWords.views))
        } message: {
            let catalog = model.marfa.catalog
            if catalog.viewsAreWhole {
                EmptyState(Text(Words.noViews.string), detail: Text(Words.noViewsHint.string))
            } else if let error = catalog.viewsFailure {
                EmptyState(
                    Text(Words.couldNotReadList.string), reason: Text(verbatim: Words.reason(error)),
                    actionTitle: Text(DesignWords.tryAgain), actionSymbol: nil,
                    onAction: { Task { await catalog.read(.views) } })
            } else {
                LoadingSpinner()
            }
        }
    }
}

/// The saved views as tabs, the one shown first among them.
private struct ViewRow: View {
    let model: ShellModel
    let listing: (any ItemListing)?

    var body: some View {
        let views = model.marfa.catalog.savedViews
        let tabs = views.map {
            TypeTab(id: $0.id, name: $0.title, count: selection.wrappedValue == $0.id ? listing?.total : nil)
        }
        TypeTabs(tabs, selection: selection, moreName: .moreViews)
    }

    private var selection: Binding<String> {
        Binding(
            get: {
                if case .view(let id) = model.place { return id }
                return ""
            },
            set: { model.go(to: .view($0)) })
    }
}

/// The list's filters as tokens, with + to open the filter editor.
private struct ListFilterRow: View {
    let model: ShellModel
    // periphery:ignore - Used only through its binding, which Periphery does not follow.
    @State private var isEditing = false

    private var saveAsView: @MainActor () -> Void { { model.perform(.saveAsView) } }

    var body: some View {
        let narrowing = model.page.narrowing
        FilterRow(
            hasFilters: narrowing.hasFilters, isEditing: $isEditing, onSave: model.page.canSaveAsView ? saveAsView : nil
        ) {
            if let tier = narrowing.tier {
                FilterToken(value: RowText.tier(tier.tier) ?? "") {
                    var changed = model.page.narrowing
                    changed.tier = nil
                    model.page.setNarrowing(changed)
                }
            }
            ForEach(narrowing.tags, id: \.self) { tag in
                FilterToken(label: DesignWords.filterTagged.string, value: tag) {
                    var changed = model.page.narrowing
                    changed.tags.removeAll { $0 == tag }
                    model.page.setNarrowing(changed)
                }
            }
            ForEach(narrowing.conditions) { condition in
                FilterToken(
                    label: Words.filterField(condition.field), value: FilterValues.name(condition, model: model)
                ) {
                    var changed = model.page.narrowing
                    changed.conditions.removeAll { $0.id == condition.id }
                    if changed.conditions.count < 2 { changed.matchesAny = false }
                    model.page.setNarrowing(changed)
                }
            }
        } editor: {
            ListFilterEditor(model: model)
        }
    }
}

/// The values a filter's field can take, and their names.
@MainActor
enum FilterValues {
    static func choices(_ field: FilterCondition.Field, model: ShellModel) -> [(value: String, name: String)] {
        switch field {
        case .tier: TierChoice.allCases.map { ($0.rawValue, RowText.tier($0.tier) ?? $0.rawValue) }
        case .tag: model.marfa.catalog.tags.map { ($0.name, $0.name) }
        case .type: model.marfa.catalog.types.map { ($0.id, $0.plural) }
        }
    }

    static func name(_ condition: FilterCondition, model: ShellModel) -> String {
        let named = choices(condition.field, model: model).first { $0.value == condition.value }?.name
        return named ?? condition.value
    }
}

extension FilterDraft {
    /// Whether a changed value is typed into a field, not picked from a menu, so it waits for a pause before it applies.
    @MainActor
    func typesFreely(since previous: FilterDraft, model: ShellModel) -> Bool {
        conditions.contains { condition in
            previous.conditions.first { $0.id == condition.id }?.value != condition.value
                && FilterValues.choices(condition.field, model: model).isEmpty
        }
    }
}

/// The filter editor behind a list's +: all or any of up to ten conditions, applied as they change.
private struct ListFilterEditor: View {
    let model: ShellModel
    @State private var draft: FilterDraft
    @State private var typing: Task<Void, Never>?

    init(model: ShellModel) {
        self.model = model
        _draft = State(initialValue: FilterDraft(model.page.narrowing))
    }

    var body: some View {
        FilterEditor(
            match: match, conditions: draft.conditions,
            onAdd: { draft.add() }, onRemove: { draft.remove($0) }
        ) { condition in
            FilterConditionRow(
                field: field(condition.id), how: operation(condition.id),
                operators: condition.field.canBeNegated ? [.is, .isNot] : [.is]
            ) {
                ForEach(FilterCondition.Field.allCases, id: \.self) { field in
                    Text(verbatim: Words.filterField(field)).tag(field)
                }
            } value: {
                value(condition)
            }
        }
        .onChange(of: draft) { previous, draft in
            typing?.cancel()
            if draft.isTyping(since: previous), draft.typesFreely(since: previous, model: model) {
                typing = Task {
                    try? await Task.sleep(for: Self.typingPause)
                    guard !Task.isCancelled else { return }
                    apply(draft)
                }
            } else {
                apply(draft)
            }
        }
        .onSubmit {
            typing?.cancel()
            apply(draft)
        }
        .onDisappear {
            typing?.cancel()
            apply(draft)
        }
    }

    /// How long a typed value rests before the list asks Marfa for it.
    private static let typingPause = Duration.milliseconds(500)

    private func apply(_ draft: FilterDraft) {
        let applied = draft.applied(to: model.page.narrowing)
        if applied != model.page.narrowing { model.page.setNarrowing(applied) }
    }

    @ViewBuilder private func value(_ condition: FilterCondition) -> some View {
        let choices = FilterValues.choices(condition.field, model: model)
        if choices.isEmpty {
            BoxedTextField(Text(Words.filterValue.string), text: text(condition.id))
        } else {
            PopUp(Text(Words.filterValue.string), selection: text(condition.id), width: .full) {
                if condition.value.isEmpty { Text(DesignWords.choose).tag("") }
                ForEach(choices, id: \.value) { choice in
                    Text(verbatim: choice.name).tag(choice.value)
                }
            }
        }
    }

    private var match: Binding<FilterMatch> {
        Binding(get: { draft.matchesAny ? .any : .all }, set: { draft.matchesAny = $0 == .any })
    }

    private func index(_ id: FilterCondition.ID) -> Int? { draft.conditions.firstIndex { $0.id == id } }

    private func field(_ id: FilterCondition.ID) -> Binding<FilterCondition.Field> {
        Binding(
            get: { index(id).map { draft.conditions[$0].field } ?? .tag },
            set: { field in
                guard let index = index(id) else { return }
                draft.conditions[index] = FilterCondition(id: id, field: field, value: "")
            })
    }

    private func operation(_ id: FilterCondition.ID) -> Binding<BrowserDesign.FilterOperator> {
        Binding(
            get: { index(id).map { draft.conditions[$0].isNegated ? .isNot : .is } ?? .is },
            set: { operation in
                guard let index = index(id) else { return }
                let condition = draft.conditions[index]
                draft.conditions[index] = FilterCondition(
                    id: id, field: condition.field, isNegated: operation == .isNot, value: condition.value)
            })
    }

    private func text(_ id: FilterCondition.ID) -> Binding<String> {
        Binding(
            get: { index(id).map { draft.conditions[$0].value } ?? "" },
            set: { value in
                guard let index = index(id) else { return }
                draft.conditions[index].value = value
            })
    }
}

/// The bar of actions on the selected items, floating low on the list.
struct ListSelectionBar: View {
    let model: ShellModel

    var body: some View {
        SelectionBar(count: model.page.selection.count, actions: actions) {
            model.page.selection.clear(keepingPlace: true)
        }
    }

    private var actions: [SelectionAction] {
        if model.place == .bin {
            return [
                SelectionAction(.restore, showsWord: true) { model.perform(.restore) },
                SelectionAction(.delete) { model.perform(.moveToBin) },
            ]
        }
        return [
            SelectionAction(.moveToLibrary, showsWord: true) { model.perform(.keepInLibrary) },
            SelectionAction(.addTag) { model.perform(.addTag) },
            SelectionAction(.moveToFeed) { model.perform(.moveToFeed) },
            SelectionAction(.archive) { model.perform(.archive) },
            SelectionAction(.moveToBin) { model.perform(.moveToBin) },
        ]
    }
}

/// What an empty Marfa shows: the ways things arrive.
struct EmptyMarfaView: View {
    let model: ShellModel

    /// The ways to add items that work today.
    static func ways(for model: ShellModel) -> [ArrivalWay] {
        [
            ArrivalWay(.addFiles, symbol: .upload, detail: Text(verbatim: Words.wayAddFiles.string)) {
                model.sheets.chooseFilesToAdd()
            }
        ]
    }

    var body: some View {
        EmptyMarfa(
            Text(DesignWords.emptyMarfaTitle), detail: Text(DesignWords.emptyMarfaDetail),
            ways: Self.ways(for: model))
    }
}
