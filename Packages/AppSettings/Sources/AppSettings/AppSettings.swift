import BrowserCore
import ItemLinks
import SwiftUI

/// What the settings package adds beyond the foundation.
public enum AppSettings {
    /// The commands the settings package adds.
    ///
    /// It has none: the Settings command is the foundation's, and the system binds it.
    public static let commands: [BrowserCommand] = []
}

/// The settings window, opened with Command-comma.
///
/// It holds the app's own settings and nothing of a Marfa. Its panes are General, Appearance, Editor and Shortcuts.
public struct AppSettingsView: View {
    private enum Pane: CaseIterable, Hashable {
        case general, appearance, editor, shortcuts

        var title: String {
            switch self {
            case .general: Words.general
            case .appearance: Words.appearance
            case .editor: Words.editor
            case .shortcuts: Words.shortcuts
            }
        }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .appearance: "paintbrush"
            case .editor: "textformat"
            case .shortcuts: "keyboard"
            }
        }
    }

    @Bindable private var preferences: AppPreferences
    private let shortcuts: ShortcutStore
    @Bindable private var icon: AppIconStore
    private let links: OpenLinksModel
    private let updates: (any UpdateControl)?
    private let files: FileCacheModel
    @State private var pane = Pane.general

    /// - Parameters:
    ///   - updates: The updater, or `nil` in a build that has none, which then shows no update controls.
    public init(
        preferences: AppPreferences, shortcuts: ShortcutStore, icon: AppIconStore, links: OpenLinksModel,
        updates: (any UpdateControl)?, files: FileCacheModel
    ) {
        self.preferences = preferences
        self.shortcuts = shortcuts
        self.icon = icon
        self.links = links
        self.updates = updates
        self.files = files
    }

    public var body: some View {
        NavigationSplitView {
            List(Pane.allCases, id: \.self, selection: $pane) { pane in
                Label(pane.title, systemImage: pane.symbol)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
            detail
                .navigationTitle(pane.title)
        }
        .frame(width: Metrics.windowWidth, height: Metrics.windowHeight)
    }

    @ViewBuilder private var detail: some View {
        switch pane {
        case .general: GeneralPane(preferences: preferences, links: links, updates: updates, files: files)
        case .appearance: AppearancePane(preferences: preferences, icon: icon)
        case .editor: EditorPane(preferences: preferences)
        case .shortcuts: ShortcutsPane(store: shortcuts)
        }
    }
}

extension AppTheme {
    var title: String {
        switch self {
        case .system: Words.themeAuto
        case .light: Words.themeLight
        case .dark: Words.themeDark
        }
    }
}

extension ItemOpening {
    var title: String {
        switch self {
        case .fullPane: Words.fullPane
        case .besideList: Words.besideList
        case .ownWindow: Words.newWindow
        }
    }
}

extension FileCacheLimit {
    var title: String {
        switch self {
        case .unlimited: Words.noLimit
        case .gigabytes(let count): Words.gigabytes(count)
        }
    }
}
