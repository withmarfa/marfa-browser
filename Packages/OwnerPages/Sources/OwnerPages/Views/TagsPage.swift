import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// The tags in use.
///
/// Choosing one opens its items; a search narrows the list, and ⌘F goes to it.
struct TagsPage: View {
    let surface: OwnerSurface
    @State private var query = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        let tags = surface.models.tags
        OwnerPageView(
            surface: surface, page: .tags, width: .yourMarfa, hasContent: !tags.tags.isEmpty,
            load: tags.load, reload: { await tags.reload() }
        ) {
            head
        } content: {
            listing(tags.tags)
            if let notice = countNotice(tags) {
                Text(notice.string)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
            }
        }
        .background {
            Button("") { isSearching = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
    }

    private var head: some View {
        let tags = surface.models.tags
        return MarfaHead(
            Text(Words.sectionTags.string), count: tags.isFinal ? Text(verbatim: "\(tags.tags.count)") : nil,
            lead: Text(Words.tagsLead.string)
        ) {
            BoxedTextField(Text(Words.tagsSearch.string), text: $query)
                .focused($isSearching)
                .onKeyPress(.escape) {
                    guard !query.isEmpty else { return .ignored }
                    query = ""
                    return .handled
                }
                .frame(width: PartSize.searchField)
        }
    }

    /// What the page says about the counts while they are not final, or `nil` when they are.
    private func countNotice(_ tags: TagsModel) -> Words? {
        switch tags.completeness {
        case .partial: .tagsStillArriving
        case .stale: .tagsStale
        case .complete, nil: nil
        }
    }

    @ViewBuilder private func listing(_ tags: [TagUse]) -> some View {
        let listing = TagsModel.listing(of: tags, matching: query)
        if tags.isEmpty {
            SurfaceSection {
                SurfaceRow(Text(Words.tagsEmpty.string), detail: Text(Words.tagsEmptyDetail.string))
            }
        } else {
            SurfaceSection(Text(Words.tagsMarfaOwn.string)) {
                ForEach(listing.marfa, id: \.name) { tag in
                    tagRow(
                        tag, lead: tag.name == "favorite" ? .starFilled : nil, note: note(of: tag.name),
                        opens: false)
                }
            }
            SurfaceSection(Text(Words.tagsYours.string)) {
                if listing.yours.isEmpty {
                    SurfaceRow(Text(Words.tagsNoMatch.string))
                } else {
                    ForEach(listing.yours, id: \.name) { tag in
                        tagRow(tag, lead: nil, note: nil, opens: true)
                    }
                }
            }
        }
    }

    private func note(of name: String) -> Text? {
        switch name {
        case "favorite": Text(Words.tagsFavoriteNote.string)
        case "conflicted-copy": Text(Words.tagsConflictedNote.string)
        default: nil
        }
    }

    /// A tag row.
    ///
    /// Marfa's own tags show their count but do not open, as the design has them.
    @ViewBuilder private func tagRow(_ tag: TagUse, lead: Symbol?, note: Text?, opens: Bool) -> some View {
        let row = SurfaceRow(Text(verbatim: tag.name), detail: note) {
            if let lead {
                SymbolIcon(lead, size: IconSize.rowChevron)
                    .foregroundStyle(DesignColor.textSecondary)
            }
        } trailing: {
            Text(verbatim: "\(tag.count ?? 0)")
                .textStyle(.body)
                .monospacedDigit()
                .foregroundStyle(DesignColor.textSecondary)
        }
        if opens {
            NavRow(Text(verbatim: tag.name), count: tag.count, lead: .tag) {
                surface.navigation.go(to: .tag(tag.name))
            }
        } else {
            row
        }
    }
}
