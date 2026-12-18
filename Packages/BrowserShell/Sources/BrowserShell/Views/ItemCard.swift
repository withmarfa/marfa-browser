import BrowserCore
import BrowserDesign
import SwiftUI

/// An item's gallery card with the face its mat shows, and the picture that face needs read while the card is on
/// screen.
struct ItemCard: View {
    let model: ShellModel
    let row: ItemRow
    let time: String?
    var isSelected = false

    @State private var picture: SavedPicture?
    @State private var matWidth: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let names = model.marfa.catalog.typeNames
        let ask = CardPictureAsk(
            row, names: names, matWidth: matWidth, scale: displayScale, dark: colorScheme == .dark)
        let shown = SavedPicture.shown(picture, for: ask, cached: ask.flatMap(model.cardPictures.cached))
        GalleryCard(
            Text(verbatim: RowText.name(row)), isUntitled: !RowText.hasName(title: row.title),
            type: Text(verbatim: names.label(row.type)), time: time.map { Text(verbatim: $0) },
            isSelected: isSelected, face: CardFaces.face(for: row, picture: shown, names: names)
        )
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { matWidth = $0 }
        .task(id: ask) { await read(ask) }
    }

    /// Reads the picture the card asks for.
    ///
    /// It reads only while the card is on screen: the task is cancelled when the card goes. A picture that cannot be
    /// read leaves the card to show what it would without one.
    private func read(_ ask: CardPictureAsk?) async {
        guard let ask, model.cardPictures.cached(ask) == nil else { return }
        if case .map = ask.source, ask.mapSize.width <= 0 { return }
        let read = await model.cardPictures.picture(for: ask, from: model.backend)
        guard !Task.isCancelled else { return }
        picture = SavedPicture(ask: ask, read: read.map { .read($0, ask.kind) } ?? .none)
    }
}
