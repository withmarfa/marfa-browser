import BrowserCore
import MarfaIcons
import SwiftUI

/// The start page, made only from the Marfa: favourites, what was opened lately and the places to go.
struct HomeView: View {
    let model: ShellModel
    let attention: @MainActor () -> AnyView

    /// The most items each list on Home shows.
    private static let shown = 12

    var body: some View {
        if model.isEmptyMarfa {
            EmptyMarfaView(model: model)
        } else {
            List {
                attention()
                Section(Words.places) {
                    placeButton(Words.allItems, "tray.full", .allItems, count: model.overview.count)
                    placeButton(Words.library, "books.vertical", .library)
                    placeButton(Words.feed, "dot.radiowaves.left.and.right", .feed)
                }
                if let favourites = model.favourites, favourites.count > 0 {
                    Section(Words.favourites) {
                        ForEach(0..<min(favourites.count, Self.shown), id: \.self) { index in
                            if let row = favourites.row(at: index) { HomeRow(model: model, row: row) }
                        }
                    }
                    .onAppear { favourites.prefetch(0..<Self.shown) }
                }
                let recent = model.recentRows
                if !recent.isEmpty {
                    Section(Words.recentlyOpened) {
                        ForEach(recent.prefix(Self.shown)) { row in HomeRow(model: model, row: row) }
                    }
                }
            }
            .onAppear { model.pruneRecents() }
            .onChange(of: model.recentRows.map(\.id)) { model.pruneRecents() }
        }
    }

    private func placeButton(_ title: String, _ symbol: String, _ place: Place, count: Int? = nil) -> some View {
        Button {
            model.go(to: place)
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer(minLength: 0)
                if let count { Text(count, format: .number).foregroundStyle(.secondary).monospacedDigit() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One item on Home.
private struct HomeRow: View {
    let model: ShellModel
    let row: ItemRow

    var body: some View {
        Button {
            model.open(row.id)
        } label: {
            HStack {
                TypeIcon(id: model.types.first { $0.id == row.type }?.icon).frame(width: 22)
                Text(verbatim: RowText.name(row)).lineLimit(1)
                Spacer(minLength: 0)
                Text(verbatim: model.typeNames.label(row.type)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
