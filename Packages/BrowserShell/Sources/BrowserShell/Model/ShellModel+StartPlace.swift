import BrowserCore

extension ShellModel {
    /// Opens a main window on the place the person chose to start with.
    ///
    /// The windows of one Marfa share their navigation, so only a window that finds it unmoved acts. A window that opens
    /// after the person has gone somewhere, or after a link has, shows that place. The start place is the window's
    /// first, with no step of history behind it.
    func openStartPlace() async {
        guard isUnmoved else { return rememberPlace() }
        let start = services.preferences.startPlace(in: instanceID)
        if needsCatalog(start) {
            await marfa.catalog.firstRead()
            // An empty or cancelled catalogue read cannot tell a gone place from one not read yet, so the place is
            // kept for the next window and this one stays on Home.
            guard !Task.isCancelled else { return }
        }
        guard offers(start) else { return }
        if start != .home, isUnmoved { navigation.begin(at: start) }
        rememberPlace()
    }

    private var isUnmoved: Bool {
        let hub = navigation
        return hub.place == .home && hub.openItemID == nil && hub.openRequest == nil && !hub.canGoBack
            && !hub.canGoForward
    }

    private func needsCatalog(_ place: Place) -> Bool {
        switch place {
        case .type, .tag, .view: true
        default: false
        }
    }

    /// Whether this Marfa still has the type, tag or view a place names, and whether the app has a page for a section
    /// of Your Marfa.
    private func offers(_ place: Place) -> Bool {
        switch place {
        case .type(let id): marfa.catalog.types.contains { $0.id == id }
        case .tag(let name): marfa.catalog.tags.contains { $0.name == name }
        case .view(let id): marfa.catalog.savedViews.contains { $0.id == id }
        case .yourMarfa(let section): services.panes.yourMarfaPlaces.contains { $0.section == section }
        default: true
        }
    }

    /// Keeps the place shown, for Where You Left Off.
    func rememberPlace() {
        services.preferences.setLastPlace(place, in: instanceID)
    }
}
