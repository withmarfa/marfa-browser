import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI

/// How the app looks: the colour scheme, the floating parts, the main window's bar, the window's tint, the accent, the
/// colour of a highlight in an item's text, the type icons, the icon in the Dock, the menus and the size of the
/// interface's text.
///
/// Every change fades in over ``Motion/duration``.
struct AppearancePane: View {
    @Bindable var preferences: AppPreferences
    @Bindable var icon: AppIconStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var colourPanel = ColourPanel()

    var body: some View {
        SettingsPage {
            SettingsSection(title: Words.theme.string) {
                SettingsRow(title: Words.colourScheme.string) { schemeTiles }
                SettingsPopUpRow(
                    title: DesignWords.interfaceStyle.string, selection: animated($preferences.interfaceStyle),
                    choices: InterfaceStyleChoice.allCases, name: \.title)
                // The open windows change bar at once, without fading: a bar cannot fade into a toolbar.
                SettingsPopUpRow(
                    title: Words.toolbar.string, selection: $preferences.toolbarStyle,
                    choices: ToolbarStyleChoice.allCases,
                    name: \.title)
                SettingsRow(title: DesignWords.windowTint.string, note: preferences.windowTint.summary) {
                    tintSwatches
                }
            }
            SettingsSection(title: DesignWords.colour.string) {
                SettingsRow(title: DesignWords.accentColour.string, note: preferences.accent.name) { accentSwatches }
                SettingsRow(title: Words.highlightColour.string) { highlightPopUp }
                SettingsPopUpRow(
                    title: Words.typeIcons.string, selection: animated($preferences.typeIconStyle),
                    choices: TypeIconChoice.allCases, name: \.title)
                SettingsRow(title: Words.appIcon.string, note: Words.inTheDock.string) { iconTiles }
            }
            SettingsSection(title: Words.menusAndText.string) {
                SettingsPopUpRow(
                    title: Words.menuStyle.string, note: preferences.menuStyle.note, selection: $preferences.menuStyle,
                    choices: MenuStyleChoice.allCases, name: \.title)
                SettingsPopUpRow(
                    title: Words.textSize.string, selection: $preferences.interfaceTextSize,
                    choices: AppPreferences.interfaceTextSizes, name: { Words.points($0) })
            }
        }
        .onDisappear { colourPanel.close() }
    }

    /// A binding whose changes fade, as every appearance change does.
    private func animated<Value>(_ binding: Binding<Value>) -> Binding<Value> {
        Binding {
            binding.wrappedValue
        } set: { value in
            change { binding.wrappedValue = value }
        }
    }

    private func change(_ apply: () -> Void) {
        withAnimation(Motion.animation(reduceMotion: reduceMotion), apply)
    }

    // MARK: Colour scheme

    private var schemeTiles: some View {
        let themes = AppTheme.allCases
        return ChoiceGroup(
            label: Words.colourScheme.string, count: themes.count, selected: themes.firstIndex(of: preferences.theme),
            name: { themes[$0].title },
            choose: { index in change { preferences.theme = themes[index] } },
            tile: { index, isSelected, hasKeyboard in
                VStack(spacing: Spacing.step4) {
                    SchemeTile(theme: themes[index])
                        .modifier(
                            ChoiceRing(isSelected: isSelected, hasKeyboard: hasKeyboard, cornerRadius: Radius.row))
                    Text(themes[index].title)
                        .textStyle(.subheadline)
                        .fontWeight(isSelected ? .semibold : .regular)
                        .foregroundStyle(isSelected ? DesignColor.text : DesignColor.textSecondary)
                }
            }
        )
    }

    // MARK: Window tint

    private var customTint: ColourValue? {
        if case .custom(let value) = preferences.windowTint { value } else { nil }
    }

    private var tintSwatches: some View {
        let tints = TintChoice.presets
        let customIndex = tints.count
        return ChoiceGroup(
            label: DesignWords.windowTint.string, count: customIndex + 1,
            selected: tints.firstIndex(of: preferences.windowTint) ?? customIndex,
            name: { $0 < customIndex ? tints[$0].name : Words.chooseYourOwn.string },
            choosesOnMove: { $0 < customIndex || customTint != nil },
            dividesBefore: { $0 == 1 || $0 == customIndex },
            choose: { index in
                if index < customIndex {
                    change { preferences.windowTint = tints[index] }
                } else if let custom = customTint {
                    change { preferences.windowTint = .custom(custom) }
                }
            },
            activate: { index in
                if index < customIndex {
                    change { preferences.windowTint = tints[index] }
                    return
                }
                if let custom = customTint { change { preferences.windowTint = .custom(custom) } }
                colourPanel.open(current: customTint) { value in
                    change { preferences.windowTint = .custom(value) }
                }
            },
            tile: { index, isSelected, hasKeyboard in
                let fill: Swatch.Fill =
                    index < customIndex ? .tint(tints[index]) : (customTint.map { .tint(.custom($0)) } ?? .wheel)
                Swatch(fill: fill, isSelected: isSelected, hasKeyboard: hasKeyboard)
            }
        )
    }

    // MARK: Accent

    private var customAccent: ColourValue? {
        if case .custom(let value) = preferences.accent { value } else { nil }
    }

    private var accentSwatches: some View {
        let accents = AccentChoice.presets
        let customIndex = accents.count
        return ChoiceGroup(
            label: DesignWords.accentColour.string, count: customIndex + 1,
            selected: accents.firstIndex(of: preferences.accent) ?? customIndex,
            name: { $0 < customIndex ? accents[$0].name : Words.chooseYourOwn.string },
            choosesOnMove: { $0 < customIndex || customAccent != nil },
            dividesBefore: { $0 == 1 || $0 == customIndex },
            choose: { index in
                if index < customIndex {
                    change { preferences.accent = accents[index] }
                } else if let custom = customAccent {
                    change { preferences.accent = .custom(custom) }
                }
            },
            activate: { index in
                if index < customIndex {
                    change { preferences.accent = accents[index] }
                    return
                }
                if let custom = customAccent { change { preferences.accent = .custom(custom) } }
                colourPanel.open(current: customAccent) { value in
                    change { preferences.accent = .custom(value) }
                }
            },
            tile: { index, isSelected, hasKeyboard in
                let fill: Swatch.Fill =
                    index < customIndex
                    ? .accent(accents[index]) : (customAccent.map { .accent(.custom($0)) } ?? .wheel)
                Swatch(fill: fill, isSelected: isSelected, hasKeyboard: hasKeyboard)
            }
        )
    }

    // MARK: Highlight

    /// The six colours and the accent, each with a swatch of how a highlight looks.
    private var highlightPopUp: some View {
        SettingsPopUp(title: Words.highlightColour.string, selection: $preferences.highlight) {
            ForEach(HighlightChoice.allCases, id: \.self) { choice in
                Label {
                    Text(choice.title)
                } icon: {
                    Image(nsImage: choice.colour(accent: preferences.accent).swatch(size: IconSize.glyph))
                }
                .tag(choice)
            }
        }
        .labelStyle(.titleAndIcon)
    }

    // MARK: App icon

    private var iconTiles: some View {
        let choices = AppIconChoice.allCases
        return ChoiceGroup(
            label: Words.appIcon.string, count: choices.count, selected: choices.firstIndex(of: icon.choice),
            name: { choices[$0].title }, choose: { icon.choice = choices[$0] },
            tile: { index, isSelected, hasKeyboard in
                Group {
                    if let artwork = choices[index].artwork {
                        Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: Metrics.iconTile, height: Metrics.iconTile)
                .clipShape(.rect(cornerRadius: Radius.row))
                .modifier(
                    ChoiceRing(isSelected: isSelected, hasKeyboard: hasKeyboard, cornerRadius: Radius.row, inset: 2))
            }
        )
    }
}

/// A round swatch of colour.
private struct Swatch: View {
    enum Fill {
        case tint(TintChoice)
        case accent(AccentChoice)
        /// Every colour of the wheel: the swatch that opens the Mac's colour panel.
        case wheel
    }

    let fill: Fill
    let isSelected: Bool
    let hasKeyboard: Bool

    var body: some View {
        paint
            .frame(width: Metrics.swatch, height: Metrics.swatch)
            .clipShape(.circle)
            .overlay { Circle().strokeBorder(DesignColor.line, lineWidth: Spacing.hairline) }
            .overlay {
                if isSelected {
                    Circle().fill(DesignColor.onAccent).frame(width: Metrics.swatchMark, height: Metrics.swatchMark)
                }
            }
            .overlay {
                Circle().strokeBorder(.tint, lineWidth: hasKeyboard ? 2 : 0).padding(-3)
            }
    }

    @ViewBuilder private var paint: some View {
        switch fill {
        case .tint(let choice):
            if let color = choice.windowTint.swatchColor {
                color
            } else {
                SystemSplit()
            }
        case .accent(let choice):
            if let color = choice.color {
                color
            } else {
                Color(nsColor: .controlAccentColor)
            }
        case .wheel:
            AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .pink, .red], center: .center)
        }
    }
}

/// The system's tint: the Mac's own gray, half pale and half deeper.
private struct SystemSplit: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: WindowTint.system.deskColor, location: 0.5),
                .init(color: DesignColor.controlFillStrong, location: 0.5),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A colour scheme drawn from its own tokens: a window on a desk, in light, in dark, or half of each for Auto.
private struct SchemeTile: View {
    let theme: AppTheme

    var body: some View {
        ZStack {
            switch theme {
            case .light: window(.light)
            case .dark: window(.dark)
            case .system:
                window(.light)
                window(.dark).mask(alignment: .trailing) {
                    Rectangle().frame(width: Metrics.schemeTile.width / 2)
                }
            }
        }
        .frame(width: Metrics.schemeTile.width, height: Metrics.schemeTile.height)
        .clipShape(.rect(cornerRadius: Radius.row))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.row)
                .strokeBorder(DesignColor.lineStrong, lineWidth: Spacing.hairline)
        }
        .accessibilityHidden(true)
    }

    private func window(_ scheme: ColorScheme) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle().fill(DesignColor.desk)
            UnevenRoundedRectangle(topLeadingRadius: Radius.label)
                .fill(DesignColor.sheet)
                .frame(
                    width: Metrics.schemeTile.width - Spacing.related,
                    height: Metrics.schemeTile.height - Spacing.related)
        }
        .environment(\.colorScheme, scheme)
    }
}
