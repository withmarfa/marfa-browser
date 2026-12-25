import BrowserCore
import BrowserDesign
import SwiftUI

/// The start page, made only from the Marfa: what needs the owner, the favourites, the newest of the Library, the Feed
/// and all items, and a line of facts at the foot.
struct HomeView: View {
    let model: ShellModel
    let attention: @MainActor () -> AnyView

    var body: some View {
        if model.marfa.isEmptyMarfa {
            PageContainer(spacing: Spacing.section) {
                PageTitle(Text(DesignWords.home))
            } message: {
                EmptyMarfaView(model: model)
            } foot: {
                HomeFooter(model: model)
            }
        } else {
            PageContainer {
                PageTitle(Text(DesignWords.home), bottomSpace: Spacing.step24)
                VStack(alignment: .leading, spacing: Spacing.section) {
                    attention()
                    HomeFavourites(model: model)
                    HomeLibrary(model: model)
                    HStack(alignment: .top, spacing: Spacing.section) {
                        HomeList(
                            model: model, listing: model.page.homeFeed, title: DesignWords.feed.string,
                            place: .feed)
                        HomeList(
                            model: model, listing: model.page.homeAllItems, title: Words.allItems.string,
                            place: .allItems)
                    }
                }
            } foot: {
                HomeFooter(model: model)
            }
        }
    }
}

/// The favourites as tiles, which open the item.
private struct HomeFavourites: View {
    let model: ShellModel

    var body: some View {
        if let favourites = model.marfa.favourites, favourites.count > 0 {
            VStack(alignment: .leading, spacing: Spacing.headingGap) {
                SectionHeading(Text(DesignWords.favorites))
                FavouriteTiles {
                    ForEach(0..<model.page.homeFavouriteCount, id: \.self) { index in
                        if let row = favourites.row(at: index) {
                            FavouriteTile(
                                Text(verbatim: RowText.name(row)), open: { model.open(row.id, listed: row) }
                            ) {
                                ItemTypeIcon(type: row.type, names: model.marfa.catalog.typeNames)
                            }
                            .contextMenu { RowMenu(model: model, row: row, index: index).menuItemIcons() }
                        }
                    }
                }
            }
            .homeSection(DesignWords.favorites.string)
            .onAppear { favourites.prefetch(0..<model.page.homeFavouriteCount) }
        }
    }
}

/// The newest of the Library as one line of cards.
private struct HomeLibrary: View {
    let model: ShellModel

    var body: some View {
        if let listing = model.page.homeLibrary, listing.count > 0 {
            let title = DesignWords.library.string
            VStack(alignment: .leading, spacing: Spacing.headingGap) {
                SectionHeading(
                    Text(verbatim: title),
                    count: model.page.homeCount(of: listing).map { Text($0, format: .number) },
                    actionLabel: Text(verbatim: Words.showAllIn(title)), onAction: { model.go(to: .library) })
                // Closer than a gallery's cards, and 24 under the heading, as Home's design sets them.
                HStack(alignment: .top, spacing: Spacing.step16) {
                    ForEach(0..<PartSize.homeCards, id: \.self) { index in
                        if let row = listing.row(at: index) {
                            ShellCard(model: model, row: row, index: nil, selectable: false, placement: .home)
                                .id(row.id)
                                .onAppear { LaunchSignposts.homeDrawn() }
                        } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.top, Spacing.step16)
                .padding(.horizontal, Spacing.textEdge)
            }
            .homeSection(title)
            .onAppear {
                LaunchSignposts.homeRead()
                listing.prefetch(0..<PartSize.homeCards)
            }
        }
    }
}

/// The newest few of a list, as compact rows, with Show All.
private struct HomeList: View {
    let model: ShellModel
    let listing: (any ItemListing)?
    let title: String
    let place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.headingGap) {
            SectionHeading(
                Text(verbatim: title), count: model.page.homeCount(of: listing).map { Text($0, format: .number) },
                actionLabel: Text(verbatim: Words.showAllIn(title)), onAction: { model.go(to: place) })
            if let listing {
                VStack(spacing: 0) {
                    ForEach(0..<min(listing.count, PartSize.homeRows), id: \.self) { index in
                        if let row = listing.row(at: index) {
                            ListRow {
                                ItemTypeIcon(type: row.type, names: model.marfa.catalog.typeNames)
                            } name: {
                                RowName(Text(verbatim: RowText.name(row)))
                            } columns: {
                                ListCell(
                                    Text(verbatim: ShellDates.when(row.created)), width: ColumnWidth.date,
                                    alignment: .trailing)
                            }
                            .clicks(select: nil) { model.open(row.id, listed: row) }
                            .modifier(OpensFromKeyboard(isOn: true) { model.open(row.id, listed: row) })
                            .itemElement(
                                label: [
                                    RowText.name(row), model.marfa.catalog.typeNames.label(row.type),
                                    ShellDates.when(row.created),
                                ].joined(separator: ", ")
                            ) { model.open(row.id, listed: row) }
                            .contextMenu { RowMenu(model: model, row: row, index: index).menuItemIcons() }
                            .onAppear { LaunchSignposts.homeDrawn() }
                        } else {
                            Color.clear.scaledFrame(height: RowHeight.list)
                        }
                    }
                }
                .onAppear { listing.prefetch(0..<PartSize.homeRows) }
                .onChange(of: listing.count > 0, initial: true) { _, hasRows in
                    if hasRows { LaunchSignposts.homeRead() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .homeSection(title)
    }
}

/// The line at the foot of Home: the Marfa's address and how many items it holds, once they are counted, or that it is
/// still filling.
///
/// Its size and when it was last backed up are owner reads the shell does not make, so they are not here.
private struct HomeFooter: View {
    let model: ShellModel

    var body: some View {
        StatusLine {
            if let host = model.services.instanceHost {
                Text(verbatim: host)
            }
            if let summary = model.page.homeSummary {
                Text(verbatim: summary)
            }
        }
        // The line stays while the page scrolls, so it stands clear of what the page cuts off above it.
        .padding(.top, Spacing.step16)
    }
}

extension View {
    /// Makes a section of Home one container for VoiceOver, named by its heading, so its rows are read together.
    fileprivate func homeSection(_ title: String) -> some View {
        accessibilityElement(children: .contain).accessibilityLabel(Text(verbatim: title))
    }
}
