#if DEBUG
import SwiftUI

/// The tokens on one page: the colors, the text styles, the type icons and the symbols.
struct TokenGallery: View {
    private let types: [(icon: String, type: String)] = [
        ("lucide:sticky-note", "core.note"), ("lucide:highlighter", "core.highlight"),
        ("lucide:book-open", "core.media.book"), ("lucide:bookmark", "core.bookmark"),
        ("lucide:calendar", "core.event"), ("lucide:map-pin", "core.entity.place"),
        ("lucide:square-check-big", "core.task"), ("lucide:table", "core.table"),
        ("lucide:user", "core.entity.person"), ("lucide:messages-square", "core.conversation"),
        ("lucide:message-square", "core.message"), ("lucide:file-image", "core.file.image"),
        ("lucide:layers", "core.collection"), ("lucide:globe", "core.file.webpage"),
        ("lucide:file-music", "core.file.audio"), ("lucide:file-video-camera", "core.file.video"),
        ("lucide:library-big", "core.media"), ("lucide:disc-3", "core.media.album"),
        ("lucide:circle-play", "core.media.episode"), ("lucide:film", "core.media.film"),
        ("lucide:gamepad-2", "core.media.game"), ("lucide:tv", "core.media.series"),
        ("lucide:audio-lines", "core.media.song"), ("lucide:file", "core.file"),
        ("lucide:shapes", "core.entity"), ("lucide:newspaper", "core.media.article"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(96), spacing: Spacing.step8), count: 8), spacing: 8) {
                ForEach(ColorAsset.allCases, id: \.self) { asset in
                    VStack(spacing: Spacing.step4) {
                        RoundedRectangle(cornerRadius: Radius.row)
                            .fill(asset.color)
                            .frame(height: 32)
                            .overlay { RoundedRectangle(cornerRadius: Radius.row).strokeBorder(DesignColor.line) }
                        Text(verbatim: asset.rawValue).textStyle(.subheadline)
                    }
                }
            }
            VStack(alignment: .leading, spacing: Spacing.step8) {
                ForEach(TextStyle.allCases, id: \.self) { style in
                    Text(verbatim: "\(style): Lisbon in May, what we decided").textStyle(style)
                }
                Text(verbatim: "A link, and a notice's action").foregroundStyle(.accentText)
                Text(verbatim: "Feed")
                    .textStyle(.callout)
                    .foregroundStyle(.accentText)
                    .padding(.horizontal, 7)
                    .frame(height: PartSize.label)
                    .background(.accentTint, in: .rect(cornerRadius: Radius.label))
            }
            HStack(spacing: Spacing.step12) {
                ForEach(types, id: \.type) { type in
                    TypeIcon(type.icon, family: .of(type: type.type))
                }
            }
            HStack(spacing: Spacing.step12) {
                ForEach(types, id: \.type) { type in
                    TypeIcon(type.icon, family: .of(type: type.type), size: 32)
                }
            }
            .environment(\.typeIconStyle, .gray)
            HStack(spacing: Spacing.step12) {
                let marks: [String?] = [
                    "simple-icons:apple", "simple-icons:github", "simple-icons:googlecalendar", "simple-icons:rss",
                    "simple-icons:todoist", "simple-icons:no-such-brand", nil,
                ]
                ForEach(marks, id: \.self) { id in
                    MarfaIconView(id, fallback: .more, size: 32)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28)), count: 22), spacing: Spacing.step8) {
                ForEach(Symbol.allCases, id: \.self) { symbol in
                    SymbolIcon(symbol, box: 28).foregroundStyle(DesignColor.textSecondary)
                }
            }
        }
        .foregroundStyle(DesignColor.text)
        .padding(Spacing.step24)
        .frame(width: 900, alignment: .leading)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    TokenGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    TokenGallery().preferredColorScheme(.dark)
}
#endif
