import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import UniformTypeIdentifiers

/// The page of a place that is a list: its title or tabs, its filters, the rows or cards, and the selection bar.
struct ListPage: View {
    let model: ShellModel
    @State private var filtersShown = false
    /// Whether the spinner showed while the list was read, so the list fades in; a quick read swaps with no fade.
    @State private var spinnerShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let listing = model.listing {
                ListContent(model: model, listing: listing, filtersShown: $filtersShown)
            } else {
                PageState {
                    unreadHeader
                } message: {
                    LoadingSpinner(onShow: { spinnerShown = true })
                }
            }
        }
        .transition(.opacity)
        .animation(spinnerShown ? Motion.animation(reduceMotion: reduceMotion) : nil, value: model.listing == nil)
        .onChange(of: model.listing == nil) { if !$1 { spinnerShown = false } }
        // The filter row moves the rows under it, whether the filter button or a filter being set shows it.
        .motion(value: ListHeader.showsFilters(model: model, filtersShown: filtersShown))
        // An inset, not a bar: the selection bar floats, so the rows around it keep no scroll edge effect.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if showsSelectionBar {
                    ListSelectionBar(model: model)
                        .padding(.bottom, Spacing.step16)
                        .frame(maxWidth: .infinity)
                        .transition(.motion(from: .bottom))
                }
            }
        }
        // The selection bar moves the page's inset, so the rows move with it.
        .motion(value: showsSelectionBar)
        .onChange(of: model.place) { filtersShown = false }
    }

    private var showsSelectionBar: Bool { !model.selection.isEmpty && model.listing != nil }

    /// What tops a place whose list is not made yet, which is a view whose query is still being read: the views' tabs,
    /// where they will be.
    @ViewBuilder private var unreadHeader: some View {
        if case .view(let id) = model.place, model.savedViews.contains(where: { $0.id == id }) {
            ViewRow(model: model, listing: nil)
        } else {
            PageTitle(Text(verbatim: WindowTitle.text(for: model)))
        }
    }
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
                switch model.display {
                case .list: ItemListView(model: model, listing: listing) { header }
                case .gallery: GalleryView(model: model, listing: listing) { header }
                }
            } else {
                PageState {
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

    private var header: some View {
        ListHeader(model: model, listing: listing, filtersShown: $filtersShown)
    }

    @ViewBuilder private var emptyState: some View {
        if let error = listing.error {
            EmptyState(
                Text(Words.couldNotReadList), reason: Text(verbatim: Words.reason(error)),
                actionTitle: Text(DesignWords.tryAgain), actionSymbol: nil,
                onAction: { Task { await listing.refresh() } })
        } else if listing.isLoading || listing.completeness == .partial {
            LoadingSpinner(onShow: { spinnerShown = true })
        } else if model.isEmptyMarfa {
            EmptyMarfaView(model: model)
        } else if model.narrowing.isNarrowed {
            EmptyState(
                Text(Words.nothingMatches), detail: Text(Words.nothingMatchesHint),
                actionTitle: Text(Words.clearNarrowing), actionSymbol: nil,
                onAction: { model.setNarrowing(model.narrowing.cleared) })
        } else if model.place == .bin {
            EmptyState(Text(Words.emptyPlace(.bin)))
        } else {
            EmptyState(
                Text(DesignWords.emptyListTitle), detail: Text(DesignWords.emptyListDetail),
                actionTitle: Text(DesignWords.newItem), onAction: { Task { await model.newItem() } })
        }
    }
}

/// A page that holds a message in place of its content, such as a list with no row.
///
/// What tops the page sits where it does on a full page, and the message takes the room under it. In a window too
/// short for both, the page scrolls, so nothing is pushed up under the bar.
struct PageState<Header: View, Message: View, Foot: View>: View {
    private let spacing: CGFloat
    private let header: Header
    private let message: Message
    private let foot: Foot

    init(
        spacing: CGFloat = 0, @ViewBuilder header: () -> Header, @ViewBuilder message: () -> Message,
        @ViewBuilder foot: () -> Foot
    ) {
        self.spacing = spacing
        self.header = header()
        self.message = message()
        self.foot = foot()
    }

    var body: some View {
        PageContainer {
            AtLeastAsTall {
                // As tall as the page shows, less the room the container keeps under its last part.
                Color.clear.containerRelativeFrame(.vertical) { height, _ in max(0, height - Spacing.step24) }
                VStack(alignment: .leading, spacing: spacing) {
                    header
                    message
                }
            }
        } foot: {
            foot
        }
    }
}

extension PageState where Foot == EmptyView {
    init(@ViewBuilder header: () -> Header, @ViewBuilder message: () -> Message) {
        self.init(header: header, message: message, foot: { EmptyView() })
    }
}

/// Lays its second view over the height of its first, or over its own where that is taller.
///
/// A scroll view offers its content no height, so a message cannot be centred in it by filling what it is offered.
private struct AtLeastAsTall: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let offered = ProposedViewSize(width: proposal.width, height: nil)
        let sizes = subviews.map { $0.sizeThatFits(offered) }
        return CGSize(
            width: proposal.width ?? sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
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
        canFilter(model.place) && (filtersShown || model.narrowing.hasFilters)
    }

    private static func canFilter(_ place: Place) -> Bool {
        if case .view = place { return false }
        return place != .bin
    }

    private var canFilter: Bool { Self.canFilter(model.place) }

    private var showsFilters: Bool { Self.showsFilters(model: model, filtersShown: filtersShown) }

    private var count: Text { Text(listing.count, format: .number) }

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
            title: title, count: count, type: foldedType, names: model.typeNames, filterIsOn: showsFilters,
            canFilter: canFilter, onUp: goUp, onFilter: toggleFilters)
    }

    /// Goes up to the list of the place's kind, or is nil where the place has no parent.
    private var goUp: (@MainActor () -> Void)? {
        guard let parent = ListHeaderRules.parent(of: model.place) else { return nil }
        return { model.go(to: parent) }
    }

    /// The name of the place, which for a collection is the collection's own name.
    private var foldedName: String {
        if case .collection = model.place, let name = model.placeItem?.row(at: 0).map(RowText.name), !name.isEmpty {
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
            PageTitle(Text(DesignWords.bin), count: count) {
                if listing.count > 0 {
                    CommandButton(command: .emptyBin, .plain, isSmall: true, minimumWidth: 0) {
                        model.requestEmptyBin()
                    }
                    .disabled(!model.isEnabled(.emptyBin))
                }
            }
        case .collection(let id):
            CollectionHeading(
                Text(verbatim: model.placeItem?.row(at: 0).map(RowText.name) ?? ""),
                count: Text(verbatim: Words.itemCount(listing.count)),
                isFavourite: model.isFavourite(id), filterIsOn: showsFilters,
                onOpenParent: { model.go(to: .type(BarPlace.collectionType)) },
                onFavourite: {
                    let isFavourite = model.isFavourite(id)
                    Task {
                        await model.apply(
                            isFavourite ? .removeTag(ShellModel.favouriteTag) : .addTag(ShellModel.favouriteTag),
                            to: [id])
                    }
                },
                onFilter: toggleFilters,
                icon: {
                    ItemTypeIcon(type: BarPlace.collectionType, names: model.typeNames, size: PartSize.titleIcon)
                },
                menu: {
                    CommandItem(.copyLink) {
                        if let link = model.shareLink(of: id) { Pasteboard.copy(link.absoluteString) }
                    }
                    CommandItem(.moveToBin) { model.requestDelete([id]) }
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
    let count: Text
    let type: String
    let names: TypeNames
    let filterIsOn: Bool
    let canFilter: Bool
    let onUp: (@MainActor () -> Void)?
    let onFilter: @MainActor () -> Void

    @ViewBuilder private var name: some View {
        title.textStyle(.headline).lineLimit(1).truncationMode(.tail)
        count.textStyle(.body).monospacedDigit().foregroundStyle(DesignColor.textSecondary).fixedSize()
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
        .frame(minHeight: PartSize.titleRow, alignment: .center)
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
        let types = model.types.filter { $0.id != BarPlace.collectionType }
        let counts = model.tabCounts.byType(in: model.types)
        let chosen = model.narrowing.types.first
        let tabTypes = ListHeaderRules.typeTabs(
            types, itemCount: listing.count, isNarrowed: model.narrowing.isNarrowed, counts: counts, chosen: chosen)
        // While the Marfa cannot count, the tab shown still has the count of the list the copy holds.
        let allCount = model.tabCounts.total ?? (chosen == nil ? listing.count : nil)
        let tabs =
            [TypeTab(id: Self.all, name: DesignWords.allTab.string, count: allCount)]
            + tabTypes.map { type in
                TypeTab(
                    id: type.id, name: type.plural,
                    count: counts.map { $0[type.id] ?? 0 } ?? (chosen == type.id ? listing.count : nil))
            }
        TypeTabs(tabs, selection: selection, filterIsOn: filterIsOn, onFilter: onFilter)
            .task(id: CountKey(query: model.typeCountQuery, items: model.overview.count)) { await readCounts() }
    }

    private struct CountKey: Equatable {
        let query: ItemQuery?
        let items: Int
    }

    /// Reads the counts after a short wait, so a run of changes asks once.
    private func readCounts() async {
        guard let query = model.typeCountQuery, model.tabCounts !== model.marfaTypeCounts else { return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        await model.typeCounts.load(query, from: model.backend)
    }

    private var selection: Binding<String> {
        Binding(
            get: { model.narrowing.types.first ?? Self.all },
            set: { chosen in
                var changed = model.narrowing
                changed.choose(type: chosen == Self.all ? nil : chosen)
                model.setNarrowing(changed)
            })
    }
}

/// The saved views as tabs, the one shown first among them.
private struct ViewRow: View {
    let model: ShellModel
    let listing: (any ItemListing)?

    var body: some View {
        let views = model.savedViews
        let tabs = views.map {
            TypeTab(id: $0.id, name: $0.title, count: selection.wrappedValue == $0.id ? listing?.count : nil)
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
    @State private var isEditing = false

    private var saveAsView: @MainActor () -> Void { { model.perform(.saveAsView) } }

    var body: some View {
        let narrowing = model.narrowing
        FilterRow(
            hasFilters: narrowing.hasFilters, isEditing: $isEditing, onSave: model.canSaveAsView ? saveAsView : nil
        ) {
            if let tier = narrowing.tier {
                FilterToken(value: Text(verbatim: RowText.tier(tier.tier) ?? "")) {
                    var changed = model.narrowing
                    changed.tier = nil
                    model.setNarrowing(changed)
                }
            }
            ForEach(narrowing.tags, id: \.self) { tag in
                FilterToken(label: Text(DesignWords.filterTagged), value: Text(verbatim: tag)) {
                    var changed = model.narrowing
                    changed.tags.removeAll { $0 == tag }
                    model.setNarrowing(changed)
                }
            }
            ForEach(narrowing.conditions) { condition in
                FilterToken(
                    label: Text(verbatim: Words.filterField(condition.field)),
                    value: Text(verbatim: FilterValues.name(condition, model: model))
                ) {
                    var changed = model.narrowing
                    changed.conditions.removeAll { $0.id == condition.id }
                    if changed.conditions.count < 2 { changed.matchesAny = false }
                    model.setNarrowing(changed)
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
        case .tag: model.tags.map { ($0.name, $0.name) }
        case .type: model.types.map { ($0.id, $0.plural) }
        }
    }

    static func name(_ condition: FilterCondition, model: ShellModel) -> String {
        let named = choices(condition.field, model: model).first { $0.value == condition.value }?.name
        return named ?? condition.value
    }
}

/// The filter editor behind a list's +: all or any of up to ten conditions, applied as they change.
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

private struct ListFilterEditor: View {
    let model: ShellModel
    @State private var draft: FilterDraft
    @State private var typing: Task<Void, Never>?

    init(model: ShellModel) {
        self.model = model
        _draft = State(initialValue: FilterDraft(model.narrowing))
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
        let applied = draft.applied(to: model.narrowing)
        if applied != model.narrowing { model.setNarrowing(applied) }
    }

    @ViewBuilder private func value(_ condition: FilterCondition) -> some View {
        let choices = FilterValues.choices(condition.field, model: model)
        if choices.isEmpty {
            BoxedTextField(Text(Words.filterValue), text: text(condition.id))
        } else {
            PopUp(Text(Words.filterValue), selection: text(condition.id), width: .full) {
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
        SelectionBar(count: model.selection.count, actions: actions) { model.selection.clear() }
    }

    private var actions: [SelectionAction] {
        if model.place == .bin {
            return [
                SelectionAction(.restore, showsWord: true) { model.perform(.putBack) },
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
    @State private var choosingFiles = false

    var body: some View {
        EmptyMarfa(
            Text(DesignWords.emptyMarfaTitle), detail: Text(DesignWords.emptyMarfaDetail),
            ways: [
                ArrivalWay(.addFiles, symbol: .upload, detail: Text(verbatim: Words.wayAddFiles)) {
                    choosingFiles = true
                },
                ArrivalWay(.emptyMarfaPlugin, symbol: .plugin, detail: Text(verbatim: Words.wayPlugin)) {
                    model.go(to: .yourMarfa(.plugins))
                },
                ArrivalWay(.emptyMarfaAgent, symbol: .gallery, detail: Text(verbatim: Words.wayAgent)) {
                    model.go(to: .yourMarfa(.appsAndKeys))
                },
            ]
        )
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) {
            result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { await model.addFiles(urls) }
        }
    }
}
