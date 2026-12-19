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
    @State private var find = PageFind()
    @Environment(\.findTarget) private var findTarget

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
        .onAppear { findTarget?.show(find) }
        .onDisappear { findTarget?.remove(find) }
    }

    private var head: some View {
        let tags = surface.models.tags
        return MarfaHead(
            Text(Words.sectionTags.string), count: tags.isFinal ? Text(verbatim: "\(tags.tags.count)") : nil,
            lead: Text(Words.tagsLead.string)
        ) {
            PageSearchField(text: $query, prompt: Words.tagsSearch.string, focusRequests: find.requests)
                .scaledFrame(width: ControlWidth.text)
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
                    tagRow(tag, lead: tag.name == "favorite" ? .starFilled : .tag, note: note(of: tag.name))
                }
            }
            SurfaceSection(Text(Words.tagsYours.string)) {
                if listing.yours.isEmpty {
                    SurfaceRow(Text(Words.tagsNoMatch.string))
                } else {
                    ForEach(listing.yours, id: \.name) { tag in
                        tagRow(tag, lead: .tag, note: nil)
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

    /// A tag row, which opens the tag's items: Marfa's own tags too, which are tags like any other.
    private func tagRow(_ tag: TagUse, lead: Symbol, note: Text?) -> some View {
        NavRow(Text(verbatim: tag.name), note: note, count: tag.count, lead: lead) {
            surface.navigation.go(to: .tag(tag.name))
        }
    }
}
