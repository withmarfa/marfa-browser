import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The window's bar: back and forward and the four places, then one group for each function.
///
/// The groups are the status, Display or the open item's buttons, New, and Your Marfa. A fixed spacer follows each
/// group, inside the group's own condition, so each group has its own background and a hidden group leaves no gap.
///
/// The bar shows no title, because the places and the page already name where the browser is. Search is the window's
/// own field, which the system puts in the bar. When the bar runs out of room, Display and New fold into its overflow
/// menu before the places do. Every button is also a menu command.
struct ShellToolbar: ToolbarContent {
    let model: ShellModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(Words.back, systemImage: Symbol.back.systemName) { model.back() }
                .disabled(!model.navigation.canGoBack)
                .help(Words.back)
            Button(Words.forward, systemImage: Symbol.forward.systemName) { model.forward() }
                .disabled(!model.navigation.canGoForward)
                .help(Words.forward)
        }
        ToolbarItem(placement: .navigation) {
            PlacePicker(model: model)
        }
        .visibilityPriority(.high)
        if model.heldChanges.showsButton(status: SyncStatus(model: model), setAside: model.setAside.items.count) {
            ToolbarItem(placement: .primaryAction) {
                StatusButton(model: model)
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        if model.navigation.openItemID != nil {
            ToolbarItemGroup(placement: .primaryAction) {
                ItemShareButtons(model: model)
                Button(Words.properties, systemImage: Symbol.info.systemName) { model.perform(.toggleInfo) }
                    .help(Words.properties)
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
        } else if model.listing != nil || model.place == .home {
            ToolbarItem(placement: .primaryAction) {
                DisplayMenu(model: model)
            }
            .visibilityPriority(.low)
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            NewItemMenu(model: model)
        }
        .visibilityPriority(.low)
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button {
                model.go(to: .yourMarfa(.overview))
            } label: {
                Label {
                    Text(DesignWords.yourMarfa)
                } icon: {
                    Image(symbol: .gearFilled).foregroundStyle(.tint)
                }
            }
            .help(Text(DesignWords.yourMarfa))
        }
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
}

/// The places as one segmented control, which the bar folds into its overflow menu when the window is narrow.
struct PlacePicker: View {
    let model: ShellModel

    var body: some View {
        Picker(selection: selection) {
            ForEach(BarPlace.allCases, id: \.self) { place in
                Text(place.name).tag(Optional(place))
                    .selectionDisabled(place.destination(in: model) == nil)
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
            get: { BarPlace(model.place) },
            set: { chosen in
                guard let chosen, chosen != BarPlace(model.place), let place = chosen.destination(in: model) else {
                    return
                }
                model.go(to: place)
            })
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

/// The status on the bar, with the popover that says what is wrong, what still works and which changes wait or were
/// refused.
struct StatusButton: View {
    let model: ShellModel
    @State private var isShown = false

    var body: some View {
        let status = SyncStatus(model: model)
        let held = model.heldChanges.changes
        let setAside = model.setAside.items.count
        Button {
            isShown.toggle()
        } label: {
            Label {
                StatusRows.barName(status: status, held: held, setAside: setAside)
            } icon: {
                Image(
                    symbol: StatusRows.barShowsWarning(status: status, held: held, setAside: setAside)
                        ? .warning : .sync)
            }
            .labelStyle(.titleAndIcon)
        }
        .foregroundStyle(DesignColor.textSecondary)
        .help(StatusRows.barName(status: status, held: held, setAside: setAside))
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            StatusPanel(model: model, status: status, held: held)
        }
        .task(id: isShown) {
            if isShown { await model.heldChanges.refresh() }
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

/// The Display menu: how the list shows, where items open, its order, columns and grouping.
struct DisplayMenu: View {
    let model: ShellModel

    var body: some View {
        let choices = DisplayChoices(model: model)
        Menu {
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
                    Text(DesignWords.sortCreated).tag(SortChoice.created)
                    Text(DesignWords.sortEdited).tag(SortChoice.edited)
                    Text(DesignWords.sortDate).tag(SortChoice.date)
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
        } label: {
            Label(DesignWords.display, symbol: .display)
        }
        .menuIndicator(.hidden)
        .help(Text(DesignWords.display))
    }

    private var opening: Binding<ItemOpening> {
        Binding(
            get: { model.services.preferences.itemOpening == .besideList ? .besideList : .fullPane },
            set: { model.services.preferences.itemOpening = $0 })
    }

    private var sort: Binding<SortChoice> {
        Binding(
            get: { model.narrowing.sort },
            set: {
                var changed = model.narrowing
                changed.sort = $0
                model.setNarrowing(changed)
            })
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
    let model: ShellModel
    @Environment(\.typeIconStyle) private var iconStyle

    var body: some View {
        let menu = NewMenuTypes(types: model.types, counts: model.sidebarCounts.own)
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
            Task { await model.newItem() }
        }
        .labelStyle(.titleAndIcon)
        .help(Words.newItem)
    }

    private func item(_ entry: NewMenuTypes.Entry) -> some View {
        Button {
            Task { await model.newItem(type: entry.id) }
        } label: {
            Label {
                Text(verbatim: entry.name)
            } icon: {
                MenuTypeIcon.image(
                    model.typeNames.entry(entry.id)?.icon, family: model.typeNames.family(entry.id), style: iconStyle)
            }
        }
    }
}

/// Shares the open item's link.
struct ItemShareButtons: View {
    let model: ShellModel

    var body: some View {
        if let id = model.navigation.openItemID, let link = model.shareLink(of: id) {
            ShareLink(item: link) { Label(Words.share, systemImage: Symbol.share.systemName) }
                .help(Words.share)
        }
    }
}
