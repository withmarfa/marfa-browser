import SwiftUI

/// Rows in one hairline group: a rounded rectangle on the sheet's color with a hairline edge, and a hairline between
/// each row and the next.
///
/// Home's notices, the ways things arrive in an empty Marfa and the settings rows are drawn in it. Each view in
/// `content` is one row; the group adds no inset, so each row keeps its own height and edges. With no rows, draw no
/// group.
public struct SurfaceGroup<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        Group(subviews: content) { rows in
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Rectangle()
                            .fill(DesignColor.line)
                            .frame(height: Spacing.hairline)
                    }
                    row
                }
            }
        }
        .background(DesignColor.sheet)
        .clipShape(.rect(cornerRadius: Radius.surface))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.surface)
                .strokeBorder(DesignColor.line, lineWidth: Spacing.hairline)
                .allowsHitTesting(false)
        }
    }
}

/// A row of a ``SurfaceGroup`` that names a thing: its name, a line under it, and what it shows or does at its end.
///
/// A lead, such as a tile, sits before the name; a trailing control, such as a toggle or buttons, after it.
public struct SurfaceRow<Lead: View, Trailing: View>: View {
    private let name: Text
    private let detail: Text?
    private let lead: Lead
    private let trailing: Trailing

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - name: What the row is.
    ///   - detail: One line under it, in the secondary color.
    ///   - lead: What sits before the name.
    ///   - trailing: What sits at the row's end.
    public init(
        _ name: Text, detail: Text? = nil, @ViewBuilder lead: () -> Lead, @ViewBuilder trailing: () -> Trailing
    ) {
        self.name = name
        self.detail = detail
        self.lead = lead()
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: Spacing.step12) {
            lead
            VStack(alignment: .leading, spacing: Spacing.tight) {
                name.textStyle(.body).foregroundStyle(DesignColor.text)
                if let detail {
                    detail.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, Spacing.step8)
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(minHeight: RowHeight.settings)
    }
}

extension SurfaceRow where Lead == EmptyView, Trailing == EmptyView {
    /// Creates a row with only its name and the line under it.
    public init(_ name: Text, detail: Text? = nil) {
        self.init(name, detail: detail, lead: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension SurfaceRow where Lead == EmptyView {
    /// Creates a row with a trailing control and no lead.
    public init(_ name: Text, detail: Text? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(name, detail: detail, lead: { EmptyView() }, trailing: trailing)
    }
}

#if DEBUG
struct SurfaceGroupGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            SurfaceGroup {
                row("Show the formatting bar", value: "On")
                row("Text size", value: "15")
                row("Keep deleted items for", value: "60 days")
            }
            SurfaceGroup {
                row("One row alone", value: "640 MB")
            }
            SurfaceGroup {
                SurfaceRow(Text(verbatim: "Its files"), detail: Text(verbatim: "In marfa-server, in your home folder."))
                SurfaceRow(Text(verbatim: "Marfa"), detail: Text(verbatim: "Running, version 0.0.137")) {
                    SymbolIcon(.cloud, size: PartSize.icon, box: PartSize.tile)
                        .foregroundStyle(DesignColor.textSecondary)
                } trailing: {
                    CommandButton(.done, isSmall: true, action: nothing)
                }
            }
            SurfaceGroup {
                ChoiceRow(
                    Text(verbatim: "On this Mac"), detail: Text(verbatim: "Install Marfa here, for this Mac only."),
                    minHeight: PartSize.setupChoice, action: nothing)
                ChoiceRow(
                    Text(verbatim: "Drop files"), detail: Text(verbatim: "Into this window."), symbol: .upload,
                    action: nothing)
            }
        }
        .frame(width: 480)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }

    private func row(_ name: String, value: String) -> some View {
        HStack {
            Text(verbatim: name).foregroundStyle(DesignColor.text)
            Spacer(minLength: Spacing.step12)
            Text(verbatim: value).foregroundStyle(DesignColor.textSecondary)
        }
        .textStyle(.body)
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(minHeight: RowHeight.settings)
    }
}

#Preview("Light") {
    SurfaceGroupGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    SurfaceGroupGallery().preferredColorScheme(.dark)
}
#endif
