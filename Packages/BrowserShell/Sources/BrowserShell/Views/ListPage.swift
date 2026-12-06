import BrowserCore
import Marfa
import SwiftUI

/// The page of a place that is a list: the narrowing row, the rows or cards, and the bar of actions.
struct ListPage: View {
    let model: ShellModel

    var body: some View {
        VStack(spacing: 0) {
            if model.listing != nil {
                NarrowingBar(model: model)
                Divider()
            }
            content
        }
        .overlay(alignment: .bottom) {
            if !model.selection.isEmpty, model.listing != nil {
                ActionsBar(model: model).padding(.bottom, 14)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let listing = model.listing {
            ListContent(model: model, listing: listing)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The list, or what stands in its place while it is empty, filling, loading or failed.
private struct ListContent: View {
    let model: ShellModel
    let listing: any ItemListing

    var body: some View {
        VStack(spacing: 0) {
            if listing.completeness != .complete { FillingBanner(listing: listing) }
            if let error = listing.error, listing.count == 0 {
                ContentUnavailableView {
                    Label(Words.couldNotReadList, systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: Words.reason(error))
                } actions: {
                    Button(Words.tryAgain) { Task { await listing.refresh() } }
                }
            } else if listing.count == 0 {
                emptyState
            } else {
                switch model.display {
                case .list: ItemListView(model: model, listing: listing)
                case .gallery: GalleryView(model: model, listing: listing)
                }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if listing.isLoading || listing.completeness == .partial {
            ProgressView(Words.reading).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.isEmptyMarfa {
            EmptyMarfaView(model: model)
        } else if model.narrowing.isNarrowed {
            ContentUnavailableView {
                Label(Words.nothingMatches, systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(Words.nothingMatchesHint)
            } actions: {
                Button(Words.clearNarrowing) { model.setNarrowing(model.narrowing.cleared) }
            }
        } else {
            ContentUnavailableView {
                Label(Words.emptyPlace(model.place), systemImage: "tray")
            } description: {
                Text(Words.emptyPlaceHint)
            }
        }
    }
}

/// Says that the list is still being filled, or that the copy is out of date.
private struct FillingBanner: View {
    let listing: any ItemListing

    var body: some View {
        HStack(spacing: 8) {
            if listing.completeness == .partial { ProgressView().controlSize(.small) }
            Text(listing.completeness == .partial ? Words.stillFilling : Words.outOfDate)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.quinary)
    }
}

/// What an empty Marfa shows: where things come from, and a way to start.
struct EmptyMarfaView: View {
    let model: ShellModel

    var body: some View {
        ContentUnavailableView {
            Label(Words.emptyMarfa, systemImage: "tray")
        } description: {
            Text(Words.emptyMarfaHint)
        } actions: {
            Button(Words.newItem) { Task { await model.newItem() } }
        }
    }
}

/// The type row, the tier and the tags the list can be narrowed by.
struct NarrowingBar: View {
    let model: ShellModel

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if showsTypes {
                        TypeChip(title: Words.all, selected: model.narrowing.types.isEmpty) {
                            var changed = model.narrowing
                            changed.choose(type: nil)
                            model.setNarrowing(changed)
                        }
                        ForEach(model.types) { type in
                            TypeChip(title: type.plural, selected: model.narrowing.types.contains(type.id)) {
                                var changed = model.narrowing
                                if !changed.toggle(type: type.id) { model.showNotice(Words.mostTypes) }
                                model.setNarrowing(changed)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if showsTier {
                Picker(Words.tier, selection: tier) {
                    Text(Words.bothTiers).tag(TierChoice?.none)
                    Text(Words.library).tag(TierChoice?.some(.library))
                    Text(Words.feed).tag(TierChoice?.some(.feed))
                }
                .labelsHidden()
                .fixedSize()
            }
            if !model.tags.isEmpty { tagMenu }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var showsTypes: Bool {
        if case .type = model.place { return false }
        return true
    }

    private var showsTier: Bool {
        switch model.place {
        case .allItems, .type, .tag, .collection, .bin: true
        default: false
        }
    }

    private var tier: Binding<TierChoice?> {
        Binding(
            get: { model.narrowing.tier },
            set: {
                var changed = model.narrowing
                changed.tier = $0
                model.setNarrowing(changed)
            })
    }

    private var tagMenu: some View {
        Menu {
            ForEach(model.tags) { tag in
                Toggle(
                    tag.name,
                    isOn: Binding(
                        get: { model.narrowing.tags.contains(tag.name) },
                        set: { on in
                            var changed = model.narrowing
                            changed.tags.removeAll { $0 == tag.name }
                            if on { changed.tags.append(tag.name) }
                            model.setNarrowing(changed)
                        }))
            }
        } label: {
            Label(Words.tags, systemImage: "tag")
        }
        .menuStyle(.button)
        .fixedSize()
    }
}

/// One type in the type row.
struct TypeChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(verbatim: title) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .tint(selected ? .accentColor : nil)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The bar of actions on the selected items.
struct ActionsBar: View {
    let model: ShellModel

    var body: some View {
        HStack(spacing: 10) {
            Text(Words.selected(model.selection.count)).font(.callout).monospacedDigit()
            Divider().frame(height: 16)
            if model.place == .bin {
                bar(.putBack, "arrow.uturn.backward")
                bar(.moveToBin, "trash", title: Words.deleteForGood)
            } else {
                bar(.keepInLibrary, "books.vertical")
                bar(.moveToFeed, "dot.radiowaves.left.and.right")
                bar(.archive, "archivebox")
                bar(.addTag, "tag")
                bar(.moveToBin, "trash")
            }
            Divider().frame(height: 16)
            Button(Words.clearSelection, systemImage: "xmark") { model.selection.clear() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .shadow(radius: 6, y: 2)
    }

    private func bar(_ command: BrowserCommand, _ symbol: String, title: String? = nil) -> some View {
        Button(title ?? command.title, systemImage: symbol) { model.perform(command) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(!model.isEnabled(command))
            .help(title ?? command.title)
    }
}
