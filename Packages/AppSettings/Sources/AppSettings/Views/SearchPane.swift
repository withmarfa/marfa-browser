import BrowserCore
import BrowserDesign
import Combine
import SwiftUI

/// How the palette finds items, and the items it lists before anything is typed.
///
/// Newest First and Oldest First are listed but dimmed: the palette can order its results only by best match until
/// the package's search can sort by date (withmarfa/marfa-swift#711).
struct SearchPane: View {
    @Bindable var preferences: AppPreferences
    let recentlyOpened: RecentlyOpenedModel

    var body: some View {
        SettingsPage {
            SettingsSection(title: Words.results) {
                SettingsRow(title: Words.orderResultsBy) {
                    SettingsPopUp(title: Words.orderResultsBy, selection: $preferences.searchOrder) {
                        ForEach(SearchOrder.allCases, id: \.self) { order in
                            Text(order.title).tag(order).selectionDisabled(!order.isAvailable)
                        }
                    }
                    .help(Words.orderByDateLater)
                }
                SettingsPopUpRow(
                    title: Words.searchIn, selection: $preferences.searchScope, choices: SearchScope.allCases,
                    name: \.title)
                SettingsToggleRow(
                    title: Words.showMatchingText, note: Words.showMatchingTextNote,
                    isOn: $preferences.showsMatchingLine)
            }
            SettingsSection(title: Words.beforeYouType) {
                SettingsToggleRow(title: Words.showRecentlyOpened, isOn: $preferences.showsRecentlyOpened)
                SettingsRow(title: Words.recentlyOpened, note: Words.keptOnThisMac) {
                    HStack(spacing: Spacing.step8) {
                        if let count = recentlyOpened.count {
                            SettingsValue(Words.itemCount(count))
                        }
                        SettingsButton(Words.clear) { recentlyOpened.clear() }
                            .disabled(!recentlyOpened.canClear)
                    }
                }
            }
        }
        .onAppear { recentlyOpened.refresh() }
        // The palette records an item each time one opens, in any window.
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            recentlyOpened.refresh()
        }
    }
}

extension SearchOrder {
    var title: String {
        switch self {
        case .bestMatch: Words.bestMatch
        case .newestFirst: Words.newestFirst
        case .oldestFirst: Words.oldestFirst
        }
    }
}

extension SearchScope {
    var title: String {
        switch self {
        case .libraryAndFeed: Words.libraryAndFeed
        case .library: Words.library
        }
    }
}
