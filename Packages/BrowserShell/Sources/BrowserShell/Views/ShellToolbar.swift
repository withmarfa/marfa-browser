import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

// The window's bar, in two forms that share their controls: the Standard bar the design draws on the desk, and the
// Native bar, the system's toolbar over the page. Every slot is always there, and a control with nothing to do is
// dimmed, so nothing on the bar moves on its own. Every button is also a menu command.
//
// A bar with no model is the bar of a window whose Marfa is not open yet: every control is dimmed.

/// The Standard bar: Back and Forward, the places, the search field, then the status, Display, New and the Marfa mark.
struct StandardBar: View {
    let model: ShellModel?

    var body: some View {
        BarRow {
            BackForward(model: model, iconSize: IconSize.barNavigation)
        } places: {
            BarPlaces(
                Text(Words.places), places: BarPlace.allCases, current: model.flatMap { BarPlace($0.place) },
                name: { Text($0.name) }, isAvailable: { place in model?.isAvailable(place) ?? true },
                choose: { model?.choose($0) })
        } foldedPlaces: {
            BarPlaceMenu(
                Text(Words.places), places: BarPlace.allCases, current: model.flatMap { BarPlace($0.place) },
                currentName: Text(BarPlace.currentName(of: model)), name: { Text($0.name) },
                isAvailable: { place in model?.isAvailable(place) ?? true }, choose: { model?.choose($0) })
        } field: {
            BarSearchField(
                text: SearchBinding.text(of: model), focusRequests: model?.searchFocusRequests ?? 0,
                onSubmit: { model?.submitSearch() })
        } trailing: {
            StatusSlot(model: model)
            IconMenu(.display, .display) {
                if let model { DisplayItems(model: model) }
            }
            .disabled(!DisplayItems.isAvailable(in: model))
            NewItemMenu(model: model)
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .labelStyle(.titleAndIcon)
                .menuIndicator(.hidden)
                .fixedSize()
            MarfaMarkButton(isCurrent: model?.isInYourMarfa ?? false) { model?.go(to: .yourMarfa(.overview)) }
        }
        .disabled(model == nil)
    }
}

/// The Native bar: the system's toolbar with no band, with the same controls as its items over the page.
///
/// Back, Forward and the places lead. The trailing group is, in order, the status, Search (a magnifying glass that
/// opens into a field), Display, New and Your Marfa. A toolbar's items take no modifier as a whole, so each item's
/// content is dimmed before the window's Marfa opens.
struct NativeToolbar: ToolbarContent {
    let model: ShellModel?

    var body: some ToolbarContent {
        // Back and Forward are plain buttons in one group: AppKit lays a `ControlGroup`'s buttons out after the
        // navigation items that follow it.
        ToolbarItemGroup(placement: .navigation) {
            Button(Words.back, systemImage: Symbol.back.systemName) { model?.back() }
                .disabled(model?.navigation.canGoBack != true)
                .help(Words.back)
            Button(Words.forward, systemImage: Symbol.forward.systemName) { model?.forward() }
                .disabled(model?.navigation.canGoForward != true)
                .help(Words.forward)
        }
        ToolbarItem(placement: .navigation) {
            ToolbarPlaces(model: model)
                .disabled(model == nil)
        }
        ToolbarSpacer(.flexible, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            StatusSlot(model: model)
                .disabled(model == nil)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .primaryAction) {
            BarSearchToggle(
                text: SearchBinding.text(of: model), isOpen: SearchBinding.isOpen(of: model),
                focusRequests: model?.searchFocusRequests ?? 0, onSubmit: { model?.submitSearch() }
            )
            .disabled(model == nil)
        }
        .sharedBackgroundVisibility(model?.searchShowsField == true ? .visible : .automatic)
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                if let model { DisplayItems(model: model) }
            } label: {
                Label(DesignWords.display, symbol: .display)
            }
            .menuIndicator(.hidden)
            .help(Text(DesignWords.display))
            .disabled(!DisplayItems.isAvailable(in: model))
            NewItemMenu(model: model)
                .disabled(model == nil)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button {
                model?.go(to: .yourMarfa(.overview))
            } label: {
                Label {
                    Text(DesignWords.yourMarfa)
                } icon: {
                    MarfaMark()
                }
            }
            .help(Text(DesignWords.yourMarfa))
            .disabled(model == nil)
        }
    }
}

/// Back and Forward, each dimmed when there is nowhere to go.
private struct BackForward: View {
    let model: ShellModel?
    let iconSize: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            IconButton(.back, .back, iconSize: iconSize) { model?.back() }
                .disabled(model?.navigation.canGoBack != true)
            IconButton(.forward, .forward, iconSize: iconSize) { model?.forward() }
                .disabled(model?.navigation.canGoForward != true)
        }
    }
}

/// The places in the system's toolbar, as the system's segmented control.
private struct ToolbarPlaces: View {
    let model: ShellModel?

    var body: some View {
        Picker(selection: selection) {
            ForEach(BarPlace.allCases, id: \.self) { place in
                Text(place.name).tag(Optional(place))
                    .selectionDisabled(model.map { !$0.isAvailable(place) } ?? false)
            }
        } label: {
            Text(Words.places)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private var selection: Binding<BarPlace?> {
        Binding(
            get: { model.flatMap { BarPlace($0.place) } },
            set: { chosen in
                guard let model, let chosen, chosen != BarPlace(model.place) else { return }
                model.choose(chosen)
            })
    }
}

/// What the bar's search reads and writes, which is the window's own search.
@MainActor
private enum SearchBinding {
    static func text(of model: ShellModel?) -> Binding<String> {
        Binding(get: { model?.searchText ?? "" }, set: { model?.type(inSearch: $0) })
    }

    static func isOpen(of model: ShellModel?) -> Binding<Bool> {
        Binding(get: { model?.searchShowsField ?? false }, set: { model?.setSearchOpen($0) })
    }
}

/// The four places on the bar.
///
/// Items holds every list that is not a view or a collection, so the Library, the Feed, a type, a tag and the Bin all
/// show Items as the place.
enum BarPlace: Hashable, CaseIterable {
    case home
    case items
    case views
    case collections

    /// The collection type, whose items the Collections place lists.
    static let collectionType = "core.collection"

    init?(_ place: Place) {
        switch place {
        case .home: self = .home
        case .view: self = .views
        case .collection: self = .collections
        case .type(let id) where id == Self.collectionType: self = .collections
        case .allItems, .library, .feed, .type, .tag, .bin: self = .items
        case .search, .yourMarfa: return nil
        }
    }

    var name: DesignWords {
        switch self {
        case .home: .home
        case .items: .items
        case .views: .views
        case .collections: .collections
        }
    }

    /// Where the place goes: Views to the first saved view, or `nil` while there is none.
    @MainActor func destination(in model: ShellModel) -> Place? {
        switch self {
        case .home: .home
        case .items: .allItems
        case .views: model.savedViews.first.map { .view($0.id) }
        case .collections: .type(Self.collectionType)
        }
    }

    /// What the places' menu says in a narrow window: the current place, or where the browser is when it is at none.
    @MainActor static func currentName(of model: ShellModel?) -> DesignWords {
        guard let model else { return .home }
        if let place = BarPlace(model.place) { return place.name }
        return model.isInYourMarfa ? .yourMarfa : .search
    }
}

extension ShellModel {
    /// Whether a place on the bar can be gone to now.
    func isAvailable(_ place: BarPlace) -> Bool {
        place.destination(in: self) != nil
    }

    /// Goes to a place on the bar, if it can be gone to.
    func choose(_ place: BarPlace) {
        guard let destination = place.destination(in: self) else { return }
        go(to: destination)
    }

    var isInYourMarfa: Bool {
        if case .yourMarfa = place { true } else { false }
    }
}

/// The status slot: empty while all is well, else an icon alone, gray while the first catch-up runs and orange when
/// something is wrong, with the popover that says what is wrong, what still works and which changes wait or were
/// refused.
struct StatusSlot: View {
    let model: ShellModel?
    @State private var isShown = false

    var body: some View {
        let status = model.flatMap(SyncStatus.init(model:))
        let held = model?.heldChanges.changes ?? []
        let setAside = model?.setAside.items.count ?? 0
        let shows = model?.heldChanges.showsButton(status: status, setAside: setAside) ?? false
        BarStatusButton(
            shows
                ? (StatusRows.barShowsWarning(status: status, held: held, setAside: setAside) ? .warning : .working)
                : nil,
            name: StatusRows.barName(status: status, held: held, setAside: setAside), isShown: $isShown
        ) {
            if let model { StatusPanel(model: model, status: status, held: held) }
        }
        .task(id: isShown) {
            if isShown, let model { await model.heldChanges.refresh() }
        }
    }
}

/// How the copy stands with its Marfa when the bar must say so: offline, catching up, or stopped.
enum SyncStatus: Equatable {
    case catchingUp
    case offline
    case stopped
    case signInRefused

    @MainActor init?(model: ShellModel) {
        switch model.link {
        case .offline: self = .offline
        case .stopped: self = .stopped
        case .signInRefused: self = .signInRefused
        case .connecting: self = .catchingUp
        case .online:
            guard model.overview.completeness == .partial else { return nil }
            self = .catchingUp
        }
    }
}

extension SyncStatus {
    /// The words on the bar.
    var name: Text {
        switch self {
        case .catchingUp: Text(DesignWords.gettingYourMarfa)
        case .offline: Text(Words.offline)
        case .stopped: Text(Words.notSyncing)
        case .signInRefused: Text(Words.signInAgain)
        }
    }

    /// What is wrong, at the top of the popover.
    var title: Text {
        switch self {
        case .catchingUp: Text(DesignWords.gettingYourMarfa)
        case .offline: Text(DesignWords.cantConnect)
        case .stopped: Text(verbatim: Words.linkNotice(.stopped) ?? "")
        case .signInRefused: Text(verbatim: Words.linkNotice(.signInRefused) ?? "")
        }
    }

    /// What still works.
    var detail: Text {
        switch self {
        case .catchingUp: Text(DesignWords.gettingYourMarfaDetail)
        case .offline, .stopped, .signInRefused: Text(DesignWords.cantConnectDetail)
        }
    }
}

/// The popover's content: the link's state, the first catch-up, the refused changes and the waiting ones.
struct StatusPanel: View {
    let model: ShellModel
    let status: SyncStatus?
    let held: [HeldChange]

    var body: some View {
        let names = model.typeNames
        let refused = StatusRows.setAside(model.setAside, names: names) + StatusRows.refused(held, names: names)
        let waiting = StatusRows.waiting(held, names: names)
        let changes = model.services.changes
        StatusPopover(
            title: head.title, detail: head.detail,
            progress: StatusRows.progress(changes.catchUp),
            refusedHeading: refused.isEmpty ? nil : Text(DesignWords.changesNotAccepted(refused.count)),
            refusedNote: refused.isEmpty || headSaysIt ? nil : Text(refusedNote),
            refused: refused,
            onRefused: { id, choice in perform(choice, on: id) },
            waitingHeading: waiting.isEmpty || head.isWaiting ? nil : Text(DesignWords.changesWaiting(waiting.count)),
            waiting: waiting,
            actions: actions,
            note: changes.lastCaughtUp.map {
                Text(DesignWords.updated($0.formatted(date: .abbreviated, time: .shortened)))
            })
    }

    private var tally: StatusRows.Tally { StatusRows.Tally(held, setAside: model.setAside.items.count) }

    /// What happens to the words of the changes not taken: the copy keeps a refused change's, and only this Mac's
    /// windows hold a value set aside.
    private var refusedNote: String {
        StatusRows.Tally(held).refused > 0 ? Words.refusedDetail : Words.setAsideDetail
    }

    /// Whether the head already carries the note on refused words, so the section does not repeat it.
    private var headSaysIt: Bool { status == nil && tally.refused > 0 }

    private var head: (title: Text, detail: Text, isWaiting: Bool) {
        if let status { return (status.title, status.detail, false) }
        if tally.refused > 0 {
            return (Text(DesignWords.changesNotTaken(tally.refused)), Text(refusedNote), false)
        }
        return (Text(DesignWords.changesWaiting(tally.waiting)), Text(Words.waitingDetail), true)
    }

    private var actions: [StatusAction] {
        guard let status, status != .catchingUp else { return [] }
        return [
            StatusAction(id: "retry", title: Text(DesignWords.tryAgain)) {
                Task { await model.overview.refresh() }
            }
        ]
    }

    private func perform(_ choice: String, on id: String) {
        if StatusRows.setAsideID(of: id) != nil {
            Task { await model.act(on: id, choice: choice) }
            return
        }
        guard let change = held.first(where: { $0.id == id }) else { return }
        switch choice {
        case StatusRows.Choice.open:
            if change.canOpen, let item = change.itemID { model.open(item) }
        case StatusRows.Choice.copy:
            if let text = change.text?.combined { Pasteboard.copy(text) }
        case StatusRows.Choice.again:
            if change.canSendAgain {
                Task {
                    if let words = await model.services.changes.sendAgain(id) { model.showProblem(words) }
                }
            }
        default: break
        }
    }
}

/// What the Display menu holds: how the list shows, where items open, its order, columns and grouping.
struct DisplayItems: View {
    let model: ShellModel

    /// Whether the place has anything to show differently: a list or Home, but not an item that fills the page.
    @MainActor static func isAvailable(in model: ShellModel?) -> Bool {
        guard let model, !model.itemFillsPage else { return false }
        return model.listing != nil || model.place == .home
    }

    var body: some View {
        let choices = DisplayChoices(model: model)
        if choices.showsLayout {
            Section {
                Picker(selection: Bindable(model).display) {
                    Label(DesignWords.list, symbol: .list).tag(ListDisplay.list)
                    Label(DesignWords.gallery, symbol: .gallery).tag(ListDisplay.gallery)
                } label: {
                    Text(DesignWords.showAs)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text(DesignWords.showAs)
            }
        }
        Section {
            Picker(selection: opening) {
                Label(DesignWords.fullPane, symbol: .window).tag(ItemOpening.fullPane)
                Label(DesignWords.besideTheList, symbol: .sidebarTrailing).tag(ItemOpening.besideList)
            } label: {
                Text(DesignWords.openItems)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text(DesignWords.openItems)
        }
        if choices.showsOrder {
            Divider()
            Picker(selection: sort) {
                if choices.showsViewOrder {
                    Text(DesignWords.sortViewOrder).tag(SortChoice?.none)
                    Divider()
                }
                Text(DesignWords.sortCreated).tag(SortChoice?.some(.created))
                Text(DesignWords.sortEdited).tag(SortChoice?.some(.edited))
                Text(DesignWords.sortDate).tag(SortChoice?.some(.date))
                Text(DesignWords.sortLastActivity).tag(SortChoice?.some(.lastActivity))
            } label: {
                Label(DesignWords.sortBy, symbol: .sort)
            }
        }
        if choices.showsColumns {
            Menu {
                ForEach(ListColumn.allCases, id: \.self) { column in
                    Toggle(Words.columnName(column), isOn: shows(column))
                }
                Divider()
                Toggle(isOn: layout(\.showsColumnLabels)) { Text(DesignWords.showColumnLabels) }
            } label: {
                Label(DesignWords.columns, symbol: .columns)
            }
        }
        if choices.showsGrouping || choices.showsArchived { Divider() }
        if choices.showsGrouping {
            Toggle(isOn: layout(\.groupsByDay)) { Label(DesignWords.groupByDay, symbol: .recent) }
        }
        if choices.showsArchived {
            Picker(selection: archived) {
                Text(DesignWords.archivedHide).tag(ArchivedItems.hide)
                Text(DesignWords.archivedShow).tag(ArchivedItems.show)
                Text(DesignWords.archivedOnly).tag(ArchivedItems.only)
            } label: {
                Label(DesignWords.archivedItems, symbol: .archive)
            }
        }
    }

    private var opening: Binding<ItemOpening> {
        Binding(
            get: { model.services.preferences.itemOpening == .besideList ? .besideList : .fullPane },
            set: { model.services.preferences.itemOpening = $0 })
    }

    /// The order the list is in, so a view's own order is ticked until another is chosen.
    private var sort: Binding<SortChoice?> {
        Binding(get: { model.sortSelection }, set: { model.chooseSort($0) })
    }

    private var archived: Binding<ArchivedItems> {
        Binding(
            get: { model.narrowing.archived },
            set: {
                var changed = model.narrowing
                changed.archived = $0
                model.setNarrowing(changed)
            })
    }

    private func shows(_ column: ListColumn) -> Binding<Bool> {
        Binding(
            get: { model.layout.shows(column) },
            set: { if $0 != model.layout.shows(column) { model.setLayout(model.layout.toggling(column)) } })
    }

    private func layout(_ key: WritableKeyPath<ListLayout, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.layout[keyPath: key] },
            set: {
                var changed = model.layout
                changed[keyPath: key] = $0
                model.setLayout(changed)
            })
    }
}

/// Makes a new item of a type the person may make: the types they make most, then the rest under Other.
struct NewItemMenu: View {
    let model: ShellModel?
    @Environment(\.typeIconStyle) private var iconStyle

    var body: some View {
        let menu = NewMenuTypes(types: model?.types ?? [], counts: model?.marfaTypeCounts.own)
        Menu {
            ForEach(menu.listed) { entry in item(entry) }
            if !menu.other.isEmpty {
                Divider()
                Menu(Words.otherTypes) {
                    ForEach(menu.other) { entry in item(entry) }
                }
            }
        } label: {
            Label(DesignWords.new, symbol: .plus)
        } primaryAction: {
            if let model { Task { await model.newItem() } }
        }
        .help(Words.newItem)
    }

    private func item(_ entry: NewMenuTypes.Entry) -> some View {
        Button {
            if let model { Task { await model.newItem(type: entry.id) } }
        } label: {
            Label {
                Text(verbatim: entry.name)
            } icon: {
                let names = model?.typeNames ?? TypeNames([])
                MenuTypeIcon.image(names.entry(entry.id)?.icon, family: names.family(entry.id), style: iconStyle)
            }
        }
    }
}
