import AppKit
import SwiftUI

/// The Marfa mark, flat, in the mark's Sky.
///
/// The drawing is the brand's own file (`marfa-mark.svg`, the flat Sky mark), drawn as a template in ``DesignColor/mark``.
public struct MarfaMark: View {
    private let height: CGFloat

    /// Creates the mark.
    ///
    /// - Parameter height: The mark's height. It is 293 wide for every 320 tall.
    public init(height: CGFloat = PartSize.barMark) {
        self.height = height
    }

    public var body: some View {
        if let image = MarkDrawing.image {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .scaledFrame(height: height)
                .foregroundStyle(DesignColor.mark)
                .accessibilityHidden(true)
        }
    }
}

/// The brand's mark, read once from the package's resources.
@MainActor
enum MarkDrawing {
    static let image: NSImage? = {
        guard let url = DesignResources.bundle.url(forResource: "marfa-mark", withExtension: "svg"),
            let image = NSImage(contentsOf: url)
        else { return nil }
        image.isTemplate = true
        return image
    }()
}

/// The Marfa mark at the end of the bar, which opens Your Marfa: 20 in a 28 circle.
///
/// In Your Marfa the circle is raised with a hairline edge, as a current place is. When something needs the owner, an
/// orange dot sits at its top right, ringed in the desk's colour.
public struct MarfaMarkButton: View {
    @Environment(\.windowTint) private var windowTint
    @Environment(\.barIsOnDeepTint) private var isOnDeepTint
    private let isCurrent: Bool
    private let needsAttention: Bool
    private let action: @MainActor () -> Void

    /// Creates the button.
    ///
    /// - Parameters:
    ///   - isCurrent: Whether the browser is in Your Marfa.
    ///   - needsAttention: Whether something needs the owner.
    ///   - action: Opens Your Marfa.
    public init(isCurrent: Bool, needsAttention: Bool = false, action: @escaping @MainActor () -> Void) {
        self.isCurrent = isCurrent
        self.needsAttention = needsAttention
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            MarfaMark()
                .scaledFrame(width: PartSize.control, height: PartSize.control)
                .background {
                    if isCurrent {
                        Circle().fill(isOnDeepTint ? DeepBarInk.raised : DesignColor.raised)
                            .overlay {
                                Circle().inset(by: -Spacing.hairline)
                                    .strokeBorder(
                                        isOnDeepTint ? DeepBarInk.line : DesignColor.line, lineWidth: Spacing.hairline)
                            }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if needsAttention {
                        Circle()
                            .fill(DesignColor.attention)
                            .frame(width: PartSize.attentionDot, height: PartSize.attentionDot)
                            .padding(Spacing.attentionRing)
                            .background(windowTint.deskColor, in: Circle())
                    }
                }
                .contentShape(Circle())
                .barFade()
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(.circle)
        .help(Text(Words.yourMarfa))
        .accessibilityLabel(Text(Words.yourMarfa))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
