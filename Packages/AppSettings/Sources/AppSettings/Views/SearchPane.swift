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
            SettingsSection(title: Words.results.string) {
                SettingsRow(title: Words.orderResultsBy.string) {
                    SettingsPopUp(title: Words.orderResultsBy.string, selection: $preferences.searchOrder) {
                        ForEach(SearchOrder.allCases, id: \.self) { order in
                            Text(order.title).tag(order).selectionDisabled(!order.isAvailable)
                        }
                    }
                    .help(Words.orderByDateLater.string)
                }
                SettingsPopUpRow(
                    title: Words.searchIn.string, selection: $preferences.searchScope, choices: SearchScope.allCases,
                    name: \.title)
                SettingsToggleRow(
                    title: Words.showMatchingText.string, note: Words.showMatchingTextNote.string,
                    isOn: $preferences.showsMatchingLine)
            }
            SettingsSection(title: Words.beforeYouType.string) {
                SettingsToggleRow(title: Words.showRecentlyOpened.string, isOn: $preferences.showsRecentlyOpened)
                SettingsRow(title: Words.recentlyOpened.string, note: Words.keptOnThisMac.string) {
                    HStack(spacing: Spacing.step8) {
                        if let count = recentlyOpened.count {
                            SettingsValue(Words.itemCount(count))
                        }
                        SettingsButton(Words.clear.string) { recentlyOpened.clear() }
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
        case .bestMatch: Words.bestMatch.string
        case .newestFirst: Words.newestFirst.string
        case .oldestFirst: Words.oldestFirst.string
        }
    }
}

extension SearchScope {
    var title: String {
        switch self {
        case .libraryAndFeed: Words.libraryAndFeed.string
        case .library: Words.library.string
        }
    }
}
