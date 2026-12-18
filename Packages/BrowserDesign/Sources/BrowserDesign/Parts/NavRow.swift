import SwiftUI

/// A row that opens a page: its name, an optional quiet note under it, how many it holds, and a chevron at its end.
///
/// The row fills as a list row does, when the pointer is over it. A note stands under the name and the row grows to
/// hold it. The row's buttons are on the page it opens, so it carries no button of its own.
public struct NavRow: View {
    @State private var isHovered = false
    private let title: Text
    private let lead: Symbol?
    private let note: Text?
    private let count: Int?
    private let action: @MainActor () -> Void

    /// - Parameters:
    ///   - title: The name of what the row opens.
    ///   - note: One quiet line under the name, such as a plugin's version.
    ///   - count: How many the row holds, in monospaced digits at its end.
    ///   - action: Opens the page.
    ///   - lead: A symbol drawn before the name, such as a tag for a tag.
    public init(
        _ title: Text, note: Text? = nil, count: Int? = nil, lead: Symbol? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.lead = lead
        self.note = note
        self.count = count
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.related) {
                if let lead {
                    // The gap a lead has in a `SurfaceRow`, so names line up in a group holding both.
                    SymbolIcon(lead, size: PartSize.icon)
                        .foregroundStyle(DesignColor.textSecondary)
                        .padding(.trailing, Spacing.step12 - Spacing.related)
                }
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    title
                        .textStyle(.body)
                        .foregroundStyle(DesignColor.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let note {
                        note
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let count {
                    Text(count, format: .number)
                        .textStyle(.body)
                        .monospacedDigit()
                        .foregroundStyle(DesignColor.textSecondary)
                        .fixedSize()
                }
                SymbolIcon(.forward, size: IconSize.rowChevron)
                    .foregroundStyle(DesignColor.textTertiary)
            }
            .padding(.horizontal, Spacing.textEdge)
            .padding(.vertical, Spacing.tight + Spacing.step4)
            .scaledFrame(minHeight: RowHeight.list)
            .contentShape(.rect)
            .rowFill(.none, isHovered: isHovered, radius: Radius.row)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

#if DEBUG
struct NavRowGallery: View {
    var body: some View {
        VStack(spacing: 0) {
            NavRow(Text(verbatim: "Types"), count: 31, action: nothing)
            NavRow(Text(verbatim: "travel"), count: 126, lead: .tag, action: nothing)
            NavRow(
                Text(verbatim: "Raindrop.io"),
                note: Text(verbatim: "Connector. Version 0.4.2. It runs on Mac mini."),
                action: nothing)
            NavRow(
                Text(verbatim: "Tickets"), note: Text(verbatim: "Type family. Version 0.0.14."), count: 5,
                action: nothing)
        }
        .padding(.vertical, Spacing.step8)
        .frame(width: PageWidth.yourMarfa.rawValue)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    NavRowGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    NavRowGallery().preferredColorScheme(.dark)
}
#endif
