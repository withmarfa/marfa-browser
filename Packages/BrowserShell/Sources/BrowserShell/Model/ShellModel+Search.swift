import BrowserCore

// The bar's search field, which both bars draw: what is typed goes to the Search place.

extension ShellModel {
    /// Takes what is typed in the bar's search field: the first letter goes to the Search place, and each change
    /// searches again.
    func type(inSearch text: String) {
        searchText = text
        if case .search = place {
        } else if !text.isEmpty {
            go(to: .search(""))
        }
        search(text)
    }

    /// Return in the search field: the Search place for what is typed.
    func submitSearch() {
        go(to: .search(searchText))
    }

    /// The Search command: the Search place, with the keyboard in the bar's field.
    func startSearch() {
        go(to: .search(""))
        isSearchOpen = true
        searchFocusRequests += 1
    }

    /// Opens or closes the system toolbar's search field.
    ///
    /// Closing it empties it.
    func setSearchOpen(_ isOpen: Bool) {
        isSearchOpen = isOpen
        if !isOpen, !searchText.isEmpty { type(inSearch: "") }
    }

    /// Whether the system toolbar's search shows its field: while it is open or holds words.
    var searchShowsField: Bool { isSearchOpen || !searchText.isEmpty }

    /// Keeps the field in step with the place: a search's words show in it, and any other place empties it.
    func searchFollows(_ place: Place) {
        if case .search(let text) = place {
            if text != searchText, !text.isEmpty { searchText = text }
        } else {
            searchText = ""
            isSearchOpen = false
        }
    }
}
