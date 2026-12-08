import BrowserDesign
import SwiftUI

/// One look for the bottom bar.
enum Variant: String, CaseIterable, Identifiable {
    case currentClassic
    case currentGlass
    case clear
    case clearDimmed
    case tinted
    case strongEdge
    case roundedRect
    case islands

    var id: Self { self }

    var number: String {
        switch self {
        case .currentClassic: "Now 1"
        case .currentGlass: "Now 2"
        case .clear: "A"
        case .clearDimmed: "B"
        case .tinted: "C"
        case .strongEdge: "D"
        case .roundedRect: "E"
        case .islands: "F"
        }
    }

    var title: String {
        switch self {
        case .currentClassic: "Today: Classic (the default)"
        case .currentGlass: "Today: Glass setting"
        case .clear: "Clear glass"
        case .clearDimmed: "Clear glass, dimmed, light symbols"
        case .tinted: "Regular glass, tinted"
        case .strongEdge: "Regular glass, stronger edge"
        case .roundedRect: "Regular glass, rounded rectangle"
        case .islands: "Glass islands that merge"
        }
    }

    var detail: String {
        switch self {
        case .currentClassic:
            "Solid panel colour with the bar shadow. Nothing shows through."
        case .currentGlass:
            "Settings > Appearance > Glass: the system's regular Liquid Glass capsule, no shadow."
        case .clear:
            "The system's clear glass: most see-through, as Apple uses over photos and video."
        case .clearDimmed:
            "Clear glass over a 35% dark layer, symbols always light, as Apple advises over bright content. Closest to Music."
        case .tinted:
            "Regular glass with a light wash of the accent colour."
        case .strongEdge:
            "Regular glass, plus a hand-drawn light rim and a soft shadow, so the edge reads over a plain page."
        case .roundedRect:
            "Regular glass, corners of 14 instead of a full capsule."
        case .islands:
            "Each group of controls is its own glass capsule, in one container, so they blend where they sit close."
        }
    }

    var isCurrent: Bool { self == .currentClassic || self == .currentGlass }
}

/// The bar of a kind, drawn as a variant says.
struct VariantBar: View {
    let variant: Variant
    let kind: BarKind
    let interactive: Bool

    var body: some View {
        switch variant {
        case .currentClassic:
            RealBar(kind: kind).environment(\.interfaceStyle, .classic)
        case .currentGlass:
            RealBar(kind: kind).environment(\.interfaceStyle, .glass)
        case .clearDimmed:
            RealBar(kind: kind)
                .environment(\.floatingSurfaceOverride, override)
                .environment(\.colorScheme, .dark)
        case .islands where kind != .folded:
            IslandBar(kind: kind, glass: .regular.interactive(interactive), spacing: 14)
        default:
            RealBar(kind: kind).environment(\.floatingSurfaceOverride, override)
        }
    }

    private var override: FloatingSurfaceOverride {
        let variant = variant
        let interactive = interactive
        return FloatingSurfaceOverride { content in
            switch variant {
            case .clear:
                AnyView(content.glassEffect(.clear.interactive(interactive), in: Capsule()))
            case .clearDimmed:
                AnyView(
                    content
                        .background(Color.black.opacity(0.35), in: Capsule())
                        .glassEffect(.clear.interactive(interactive), in: Capsule()))
            case .tinted:
                AnyView(content.glassEffect(.regular.tint(Color.accentColor.opacity(0.22)).interactive(interactive), in: Capsule()))
            case .strongEdge:
                AnyView(
                    content
                        .glassEffect(.regular.interactive(interactive), in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.55), .white.opacity(0.08), .white.opacity(0.25)],
                                    startPoint: .top, endPoint: .bottom),
                                lineWidth: 1
                            )
                            .allowsHitTesting(false)
                        }
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6))
            case .roundedRect:
                AnyView(content.glassEffect(.regular.interactive(interactive), in: RoundedRectangle(cornerRadius: 14)))
            default:
                AnyView(content.glassEffect(.regular.interactive(interactive), in: Capsule()))
            }
        }
    }
}
