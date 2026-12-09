import SwiftUI

/// What the bar's status slot shows.
public enum BarStatus: Sendable, Equatable {
    /// Work under way, such as the first catch-up: a gray sync symbol. It is not a warning.
    case working
    /// Something is wrong, such as the Marfa out of reach or changes not sent: an orange warning.
    case warning
}

/// The bar's status slot: always there and 28 wide, so the commands after it never move, and empty while nothing is
/// under way or wrong.
///
/// The button is an icon alone, pressed while its popover shows. The popover is the system's, with
/// ``StatusPopover`` as its content, and it closes when the slot empties.
public struct BarStatusButton<Popover: View>: View {
    private let status: BarStatus?
    private let name: Text
    @Binding private var isShown: Bool
    private let popover: Popover

    /// Creates the slot.
    ///
    /// - Parameters:
    ///   - status: What the slot shows, or `nil` to leave it empty.
    ///   - name: What is under way or wrong, for the tip and for assistive apps.
    ///   - isShown: Whether the popover shows.
    ///   - popover: What the popover says.
    public init(
        _ status: BarStatus?, name: Text, isShown: Binding<Bool>, @ViewBuilder popover: () -> Popover
    ) {
        self.status = status
        self.name = name
        _isShown = isShown
        self.popover = popover()
    }

    public var body: some View {
        slot
            // A popover left open as the slot empties would open again, unasked, with the next status.
            .onChange(of: status == nil, initial: true) { _, isEmpty in
                if isEmpty, isShown { isShown = false }
            }
    }

    @ViewBuilder private var slot: some View {
        if let status {
            Button {
                isShown.toggle()
            } label: {
                SymbolIcon(status == .warning ? .warning : .sync, size: IconButtonSize.regular.iconSize)
                    .iconButtonFace(size: .regular, isOn: isShown, tint: status == .warning ? .warning : .quiet)
            }
            .buttonStyle(.borderless)
            .buttonBorderShape(.circle)
            .help(name)
            .accessibilityLabel(name)
            .accessibilityAddTraits(isShown ? .isSelected : [])
            .popover(isPresented: $isShown, arrowEdge: .bottom) { popover }
        } else {
            Color.clear
                .scaledFrame(width: PartSize.control, height: PartSize.control)
                .accessibilityHidden(true)
        }
    }
}
