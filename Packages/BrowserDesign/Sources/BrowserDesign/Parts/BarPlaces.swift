import SwiftUI

/// The places on the bar, side by side: each one word, 28 high, 2 apart, the current one raised with a hairline edge.
///
/// A place that cannot be gone to now, such as Views with no view saved, is dimmed. Where the browser is at none of
/// them, such as in Your Marfa, none is raised.
public struct BarPlaces<Place: Hashable>: View {
    private let label: Text
    private let places: [Place]
    private let current: Place?
    private let name: (Place) -> Text
    private let isAvailable: (Place) -> Bool
    private let choose: @MainActor (Place) -> Void

    /// Creates the places.
    ///
    /// - Parameters:
    ///   - label: What the places are, for assistive apps.
    ///   - places: The places, in the bar's order.
    ///   - current: The place the browser is at, or `nil` for none of them.
    ///   - name: A place's one word.
    ///   - isAvailable: Whether a place can be gone to now.
    ///   - choose: Goes to a place.
    public init(
        _ label: Text, places: [Place], current: Place?, name: @escaping (Place) -> Text,
        isAvailable: @escaping (Place) -> Bool = { _ in true }, choose: @escaping @MainActor (Place) -> Void
    ) {
        self.label = label
        self.places = places
        self.current = current
        self.name = name
        self.isAvailable = isAvailable
        self.choose = choose
    }

    public var body: some View {
        HStack(spacing: Spacing.placeGap) {
            ForEach(places, id: \.self) { place in
                let isCurrent = place == current
                Button {
                    if !isCurrent { choose(place) }
                } label: {
                    name(place).lineLimit(1)
                }
                .buttonStyle(BarPlaceStyle(isCurrent: isCurrent))
                .disabled(!isAvailable(place))
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// The places folded into one menu for a narrow window: a raised place naming the current one, with a down chevron.
///
/// The menu is the Mac's own, and ticks the current place.
public struct BarPlaceMenu<Place: Hashable>: View {
    private let label: Text
    private let places: [Place]
    private let current: Place?
    private let currentName: Text
    private let name: (Place) -> Text
    private let isAvailable: (Place) -> Bool
    private let choose: @MainActor (Place) -> Void

    /// Creates the menu.
    ///
    /// - Parameters:
    ///   - label: What the places are, for assistive apps.
    ///   - places: The places, in the bar's order.
    ///   - current: The place the browser is at, or `nil` for none of them.
    ///   - currentName: What the menu says: the current place's word, or where the browser is when it is at none.
    ///   - name: A place's one word.
    ///   - isAvailable: Whether a place can be gone to now.
    ///   - choose: Goes to a place.
    public init(
        _ label: Text, places: [Place], current: Place?, currentName: Text, name: @escaping (Place) -> Text,
        isAvailable: @escaping (Place) -> Bool = { _ in true }, choose: @escaping @MainActor (Place) -> Void
    ) {
        self.label = label
        self.places = places
        self.current = current
        self.currentName = currentName
        self.name = name
        self.isAvailable = isAvailable
        self.choose = choose
    }

    public var body: some View {
        Menu {
            ForEach(places, id: \.self) { place in
                Toggle(isOn: Binding(get: { place == current }, set: { if $0 { choose(place) } })) {
                    name(place)
                }
                .disabled(!isAvailable(place))
            }
        } label: {
            HStack(spacing: Spacing.step6) {
                currentName.lineLimit(1)
                SymbolIcon(.chevronDown, size: PartSize.chevron)
                    .foregroundStyle(DesignColor.textSecondary)
            }
            .barPlaceFace(isCurrent: true, isPressed: false)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue(currentName)
    }
}

/// A place on the bar: its word in the quiet gray, or raised with a hairline edge and in the primary color when current.
struct BarPlaceStyle: ButtonStyle {
    let isCurrent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.barPlaceFace(isCurrent: isCurrent, isPressed: configuration.isPressed)
    }
}

extension View {
    /// Draws this as a place on the bar.
    func barPlaceFace(isCurrent: Bool, isPressed: Bool) -> some View {
        modifier(BarPlaceFace(isCurrent: isCurrent, isPressed: isPressed))
    }
}

private struct BarPlaceFace: ViewModifier {
    @Environment(\.barIsOnDeepTint) private var isOnDeepTint
    let isCurrent: Bool
    let isPressed: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field)
        content
            .foregroundStyle(isCurrent ? DesignColor.text : DesignColor.textSecondary)
            .padding(.horizontal, Spacing.placeInset)
            .scaledFrame(height: PartSize.control)
            .background {
                if isCurrent {
                    shape.fill(isOnDeepTint ? DeepBarInk.raised : DesignColor.raised)
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.field + Spacing.hairline)
                                .inset(by: -Spacing.hairline)
                                .strokeBorder(
                                    isOnDeepTint ? DeepBarInk.line : DesignColor.line, lineWidth: Spacing.hairline)
                        }
                } else if isPressed {
                    shape.fill(DesignColor.hover)
                }
            }
            .contentShape(shape)
            .barFade()
    }
}
