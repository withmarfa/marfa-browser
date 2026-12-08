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
