import SwiftUI

/// One chip in a row of ``Chips``: a word and, after it, how many.
public struct Chip: Identifiable {
    public let id: String
    public let title: Text
    public let count: Int?

    /// - Parameters:
    ///   - id: Identifies the chip, for the selection.
    ///   - title: The chip's word, such as "All" or "Connectors".
    ///   - count: How many the chip stands for, drawn after the word.
    public init(id: String, title: Text, count: Int? = nil) {
        self.id = id
        self.title = title
        self.count = count
    }
}

/// A row of chips, one chosen: the chosen one has the grey capsule and the others only their words.
///
/// It filters a list that is not made of items, such as Plugins' All, Connectors and Type Families. Each chip is a
/// button, and the chosen one is marked as selected for VoiceOver.
public struct Chips: View {
    private let chips: [Chip]
    private let selection: Binding<Chip.ID>

    /// - Parameters:
    ///   - chips: The chips, in order.
    ///   - selection: The chosen chip's ID.
    public init(_ chips: [Chip], selection: Binding<Chip.ID>) {
        self.chips = chips
        self.selection = selection
    }

    public var body: some View {
        HStack(spacing: Spacing.segment) {
            ForEach(chips) { chip in
                let isChosen = chip.id == selection.wrappedValue
                Button {
                    selection.wrappedValue = chip.id
                } label: {
                    HStack(spacing: Spacing.step6) {
                        chip.title
                            .textStyle(.body)
                        if let count = chip.count {
                            Text(count, format: .number)
                                .textStyle(.callout)
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, Spacing.step12)
                    .scaledFrame(height: PartSize.control)
                    .foregroundStyle(isChosen ? DesignColor.text : DesignColor.textSecondary)
                    .background(isChosen ? DesignColor.current : .clear, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, Spacing.textEdge)
    }
}

#if DEBUG
struct ChipsGallery: View {
    @State private var plugins = "all"
    @State private var activity = "access"

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            Chips(
                [
                    Chip(id: "all", title: Text(verbatim: "All"), count: 6),
                    Chip(id: "connectors", title: Text(verbatim: "Connectors"), count: 5),
                    Chip(id: "families", title: Text(verbatim: "Type Families"), count: 1),
                ], selection: $plugins)
            Chips(
                [
                    Chip(id: "all", title: Text(verbatim: "All")),
                    Chip(id: "access", title: Text(verbatim: "Access")),
                    Chip(id: "data", title: Text(verbatim: "Data")),
                ], selection: $activity)
        }
        .padding(.vertical, Spacing.step24)
        .frame(width: PageWidth.yourMarfa.rawValue, alignment: .leading)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    ChipsGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ChipsGallery().preferredColorScheme(.dark)
}
#endif
