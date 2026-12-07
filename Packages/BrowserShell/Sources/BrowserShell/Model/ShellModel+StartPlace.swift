import BrowserCore

extension ShellModel {
    /// Opens a main window on the place the person chose to start with.
    ///
    /// The windows of one Marfa share their navigation, so only a window that finds it unmoved acts. A window that opens
    /// after the person has gone somewhere, or after a link has, shows that place.
    func openStartPlace() {
        let hub = navigation
        if hub.place == .home, hub.openItemID == nil, !hub.canGoBack, !hub.canGoForward {
            let start = services.preferences.startPlace
            if start != .home { hub.go(to: start) }
        }
        rememberPlace()
    }

    /// Keeps the place shown, for Where You Left Off.
    ///
    /// A search is not kept: its words belong to the moment.
    func rememberPlace() {
        if case .search = place { return }
        services.preferences.lastPlace = place
    }
}
