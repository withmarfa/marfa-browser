import SwiftUI

/// The panel: 300 wide, it says where the item is, then shows the item's facts and sections.
///
/// It floats over the page, 8 in from the sheet's edges, or sits fixed beside the page in a wide window. Its body is
/// 16 in with its parts 16 apart, and scrolls when it is taller than the window. Put what says where the item is
/// first, then the item's facts, then a ``PanelSection`` for each of the rest. A floating panel is solid or Liquid
/// Glass, as the `interfaceStyle` environment value says.
public struct Panel<Content: View>: View {
    /// Where the panel sits.
    public enum Placement: Sendable {
        /// Over the page, with a shadow. Place it with `floatingPanel(_:)`.
        case floating
        /// Beside the page, behind a hairline.
        case fixed
    }

    private let placement: Placement
    private let onCustomise: (@MainActor () -> Void)?
    private let content: Content

    /// Creates a panel.
    ///
    /// - Parameters:
    ///   - placement: Where the panel sits.
    ///   - onCustomise: Opens the choice of what the panel shows. With `nil`, the panel has no foot.
    ///   - content: The panel's parts.
    public init(
        _ placement: Placement = .floating, onCustomise: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.placement = placement
        self.onCustomise = onCustomise
        self.content = content()
    }

    public var body: some View {
        switch placement {
        case .floating:
            parts
                .clipShape(.rect(cornerRadius: Radius.float))
                .floatingSurface(in: RoundedRectangle(cornerRadius: Radius.float), shadow: .float)
        case .fixed:
            parts
                .background(DesignColor.panel)
                .overlay(alignment: .leading) {
                    Rectangle().fill(DesignColor.line).frame(width: 1)
                }
        }
    }

    private var parts: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.step16) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.step16)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let onCustomise {
                Rectangle().fill(DesignColor.line).frame(height: 1)
                HStack {
                    Button(action: onCustomise) {
                        Label(.customisePanel, symbol: .checklist)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Spacing.step12)
                .frame(height: PartSize.panelFoot)
            }
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .frame(width: PartSize.panel)
    }
}

extension View {
    /// Floats a panel over this page, at its trailing side, 8 in from the page's edges.
    public func floatingPanel(@ViewBuilder _ panel: () -> some View) -> some View {
        overlay(alignment: .trailing) {
            panel().padding(Spacing.step8)
        }
    }
}

/// A section of the panel: its name with its count, a button to add to it, then its body.
///
/// A section sits above a hairline, with 16 above its name. A section with nothing in it is not drawn, unless what
/// is missing is worth saying in one quiet line.
public struct PanelSection<Content: View>: View {
    private let title: Words
    private let count: Int?
    private let showsRule: Bool
    private let onAdd: (@MainActor () -> Void)?
    private let content: Content

    /// Creates a section.
    ///
    /// - Parameters:
    ///   - title: The section's name.
    ///   - count: How many the section holds, shown after its name.
    ///   - showsRule: Whether a hairline is above the section. Pass `false` when nothing is above it in the panel.
    ///   - onAdd: Adds to the section. With `nil`, the section has no button.
    ///   - content: The section's body.
    public init(
        _ title: Words, count: Int? = nil, showsRule: Bool = true, onAdd: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.count = count
        self.showsRule = showsRule
        self.onAdd = onAdd
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step16) {
            if showsRule {
                Rectangle().fill(DesignColor.line).frame(height: 1)
            }
            VStack(alignment: .leading, spacing: Spacing.step6) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.step6) {
                    Text(title).textStyle(.headline)
                    if let count {
                        Text(count, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(DesignColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    if let onAdd {
                        Button(action: onAdd) {
                            SymbolIcon(.plus, size: 12)
                        }
                        .buttonStyle(.borderless)
                        .help(Text(Words.add))
                        .accessibilityLabel(Text(Words.add))
                    }
                }
                .frame(height: PartSize.label)
                content
            }
        }
    }
}

/// The item's facts in the panel, two to a line: a quiet label over its value.
public struct PanelFacts: View {
    private let facts: [Fact]

    private struct Fact: Identifiable {
        var id: Int
        var label: Text
        var value: Text
    }

    /// Creates the facts from each one's label and value, in the order they are shown.
    ///
    /// A long value wraps within its half of the panel.
    public init(_ facts: [(label: Text, value: Text)]) {
        self.facts = facts.enumerated().map { Fact(id: $0.offset, label: $0.element.label, value: $0.element.value) }
    }

    public var body: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: Spacing.step12, alignment: .topLeading),
                GridItem(.flexible(), alignment: .topLeading),
            ],
            alignment: .leading, spacing: 10
        ) {
            ForEach(facts) { fact in
                VStack(alignment: .leading, spacing: 2) {
                    fact.label
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                    fact.value
                }
            }
        }
    }
}

#if DEBUG
struct PanelGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step32) {
            Panel(.floating, onCustomise: nothing) { sample }
            Panel(.fixed, onCustomise: nothing) { sample }
            Panel(.floating) {
                PanelSection(.tags, showsRule: false) {
                    Text(verbatim: "Marfa found no text.")
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
            .frame(height: 120)
        }
        .frame(height: 420)
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }

    @ViewBuilder private var sample: some View {
        Text(Words.movesToBin(inDays: 26))
            .textStyle(.callout)
            .foregroundStyle(DesignColor.textSecondary)
        PanelFacts([
            (Text(Words.sortCreated), Text(verbatim: "2 Dec, 09:14")),
            (Text(Words.sortEdited), Text(verbatim: "Today, 09:14")),
            (Text(Words.groupSource), Text(verbatim: "Marfa Browser")),
            (Text(Words.groupType), Text(verbatim: "A value long enough to wrap within its half of the panel")),
        ])
        PanelSection(.links, count: 4, onAdd: nothing) {
            Text(Words.inCollection)
                .textStyle(.callout)
                .foregroundStyle(DesignColor.textSecondary)
            HStack(spacing: Spacing.step8) {
                TypeIcon("lucide:layers", family: .of(type: "core.collection"), size: PartSize.smallIcon)
                Text(verbatim: "Lisbon, May 2027")
            }
            .frame(height: RowHeight.small)
        }
        PanelSection(.tags, count: 1204, onAdd: nothing) {
            Text(verbatim: "travel   lisbon   2027")
                .foregroundStyle(DesignColor.textSecondary)
        }
    }
}

#Preview("Light") {
    PanelGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    PanelGallery().preferredColorScheme(.dark)
}

#Preview("Glass") {
    PanelGallery().environment(\.interfaceStyle, .glass)
}
#endif
