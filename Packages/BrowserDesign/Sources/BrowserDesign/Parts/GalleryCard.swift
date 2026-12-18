import AppKit
import SwiftUI

/// An item as a card in a gallery: a quiet mat, 3 by 2, that shows what the item is, and under it the item's name, its
/// type and a time.
///
/// The mat is neutral gray with no edge. A selected card has a 3-point ring round its mat, in the accent while the list
/// has the keyboard in the key window (`selectionIsActive`) and gray otherwise; the pointer changes nothing, and the
/// name is never highlighted.
///
/// What the mat shows is a miniature, drawn at one size at every interface text size, as a picture is: larger words
/// there would show less of the item and not read any better. The caption follows the text size.
public struct GalleryCard: View {
    private let title: Text
    private let isUntitled: Bool
    private let type: Text
    private let time: Text?
    private let isSelected: Bool
    private let face: CardFace
    @Environment(\.selectionIsActive) private var selectionIsActive

    /// Creates a card.
    ///
    /// - Parameters:
    ///   - title: The item's name, or the word for an item with none.
    ///   - isUntitled: Whether the item has no name, so that `title` is drawn in the secondary color.
    ///   - type: The name of the item's type.
    ///   - time: The time the list is ordered by, or `nil` for none.
    ///   - isSelected: Whether the card is selected.
    ///   - face: What the mat shows.
    public init(
        _ title: Text, isUntitled: Bool = false, type: Text, time: Text?, isSelected: Bool = false, face: CardFace
    ) {
        self.title = title
        self.isUntitled = isUntitled
        self.type = type
        self.time = time
        self.isSelected = isSelected
        self.face = face
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            mat
            VStack(alignment: .leading, spacing: Spacing.tight) {
                title
                    .textStyle(.body)
                    .foregroundStyle(isUntitled ? DesignColor.textSecondary : DesignColor.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .scaledFrame(height: TextStyle.body.linePoints)
                HStack(spacing: Spacing.step8) {
                    type.lineLimit(1).truncationMode(.tail)
                    if let time { time.monospacedDigit().lineLimit(1).fixedSize() }
                }
                .textStyle(.callout)
                .foregroundStyle(DesignColor.textSecondary)
                .scaledFrame(height: TextStyle.callout.linePoints)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var mat: some View {
        Color.clear
            .aspectRatio(CardMeasure.ratio, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    CardFaceView(face: face, size: proxy.size)
                }
            }
            .background(ColorAsset.cardMat.color)
            .clipShape(.rect(cornerRadius: CardMeasure.matRadius))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: CardMeasure.matRadius)
                        .inset(by: -CardMeasure.ring)
                        .strokeBorder(ringStyle, lineWidth: CardMeasure.ring)
                }
            }
            .accessibilityHidden(true)
    }

    private var ringStyle: AnyShapeStyle {
        selectionIsActive ? AnyShapeStyle(.accent) : AnyShapeStyle(ColorAsset.cardRingIdle.color)
    }
}

/// What a card's mat shows.
public enum CardFace {
    /// The mat alone, while what it shows is still being read.
    case blank
    /// The item's own picture, and the length of what it plays.
    ///
    /// - Parameters:
    ///   - aspect: The picture's width over its height.
    ///   - duration: The length, such as `48:10`, for an item that plays.
    case picture(Image, aspect: CGFloat, duration: Text?)
    /// An event's day as a calendar's page, and the weekday and time under it.
    case calendar(month: Text, day: Text, line: Text?)
    /// The start of the item's text on a sheet, after a task's status.
    case sheet(task: CardTask?, blocks: [Block])
    /// The type's icon, or the dashed square for a type with none, and at most one short fact, such as `ZIP`.
    case icon(String?, fact: Text?)

    /// One block of the text on a card's sheet.
    public struct Block: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case heading, paragraph, listItem
        }

        public var kind: Kind
        /// The block's words, with the line breaks it holds.
        public var text: String

        public init(_ kind: Kind, _ text: String) {
            self.kind = kind
            self.text = text
        }
    }
}

/// A task's status on its card: the group's symbol and the type's own word in a chip, then its date.
public struct CardTask {
    /// The four groups every type's status words fall in.
    public enum Group: Sendable {
        case notStarted, inProgress, completed, canceled
    }

    var group: Group
    var word: Text
    var date: Text?
    var isLate: Bool

    /// Creates a task's status.
    ///
    /// - Parameters:
    ///   - group: The status word's group.
    ///   - word: The type's own word for the status, such as `In Progress`.
    ///   - date: When it is due while open, or the day it was completed.
    ///   - isLate: Whether the day it is due has passed, so that the date is drawn in red.
    public init(_ group: Group, word: Text, date: Text? = nil, isLate: Bool = false) {
        self.group = group
        self.word = word
        self.date = date
        self.isLate = isLate
    }
}

/// The card's measurements, in points, as the design draws a card.
///
/// Only the caption's follow the text size.
private enum CardMeasure {
    static let ratio: CGFloat = 3.0 / 2.0
    static let matRadius: CGFloat = 12
    static let ring: CGFloat = 3

    /// A sheet's inset on the mat, as a share of the mat's width at the sides and of its height at the top.
    static let sheetSides: CGFloat = 0.12
    static let sheetTop: CGFloat = 0.1156
    static let sheetRadius: CGFloat = 5
    static let sheetPadding = EdgeInsets(top: 9, leading: 10, bottom: 0, trailing: 10)
    static let sheetText: CGFloat = 7.5
    static let sheetLine: CGFloat = 10
    static let blockGap: CGFloat = 3
    static let bulletIndent: CGFloat = 7
    static let bullet: CGFloat = 2.5

    static let chipHeight: CGFloat = 14
    static let chipSymbol: CGFloat = 10
    /// The point size at which a circled symbol fills `chipSymbol`, drawn at its own stroke weight.
    static let chipSymbolPoints: CGFloat = 8.5
    static let chipLineGap: CGFloat = 5
    static let chipGap: CGFloat = 3
    static let chipLeading: CGFloat = 2
    static let chipTrailing: CGFloat = 5
    static let chipAbove: CGFloat = -2
    static let chipBelow: CGFloat = 4

    /// A picture's inset on every side, at every mat size, and the shapes it is shown whole between.
    static let pictureInset: CGFloat = 12
    static let tallest: CGFloat = 3.0 / 4.0
    static let widest: CGFloat = 2
    static let pictureRadius: CGFloat = 3
    static let pictureRing: CGFloat = 0.5
    static let pictureRingOpacity = 0.14
    static let pictureShadowOpacity = 0.08
    static let pictureShadowBlur: CGFloat = 8
    static let pictureShadowDrop: CGFloat = 2

    static let badgeInset: CGFloat = 6
    static let badgeHeight: CGFloat = 18
    static let badgePadding: CGFloat = 6
    static let badgeText: CGFloat = 11
    static let badgeOpacity = 0.55

    static let tile = CGSize(width: 52, height: 56)
    static let tileRadius: CGFloat = 11
    static let tileRing: CGFloat = 0.5
    static let tileShadowOpacity = 0.06
    static let tileShadowBlur: CGFloat = 2
    static let tileShadowDrop: CGFloat = 1
    static let monthTop: CGFloat = 6.875
    static let monthHeight: CGFloat = 12
    static let monthText: CGFloat = 10
    static let monthTracking: CGFloat = 0.6
    static let dayTop: CGFloat = 19.375
    static let dayHeight: CGFloat = 30
    static let dayText: CGFloat = 27
    static let dayTracking: CGFloat = -0.54

    static let glyph: CGFloat = 26
    static let matText: CGFloat = 11
    static let matLine: CGFloat = 14
    static let matTextInset: CGFloat = 8
    static let factTracking: CGFloat = 0.22
    /// How far under the mat's middle the line under the calendar starts, and the fact under an icon.
    static let underTile: CGFloat = 28 + 8
    static let underGlyph: CGFloat = 13 + 8

    static let noIcon = "lucide:square-dashed"
}

/// The mat's face at the mat's size.
private struct CardFaceView: View {
    let face: CardFace
    let size: CGSize

    var body: some View {
        switch face {
        case .blank:
            Color.clear
        case .picture(let image, let aspect, let duration):
            CardPicture(image: image, aspect: aspect, duration: duration, mat: size)
        case .calendar(let month, let day, let line):
            CardCalendar(month: month, day: day, line: line, mat: size)
        case .sheet(let task, let blocks):
            CardSheet(task: task, blocks: blocks, mat: size)
        case .icon(let icon, let fact):
            CardIcon(icon: icon, fact: fact, mat: size)
        }
    }
}

/// A picture whole and centred, 12 in from the mat on every side; a taller one than 3 by 4 is cut from its top, and a
/// wider one than 2 by 1 from its middle.
private struct CardPicture: View {
    let image: Image
    let aspect: CGFloat
    let duration: Text?
    let mat: CGSize

    var body: some View {
        let shown = min(max(aspect, CardMeasure.tallest), CardMeasure.widest)
        let room = CGSize(
            width: max(mat.width - 2 * CardMeasure.pictureInset, 0),
            height: max(mat.height - 2 * CardMeasure.pictureInset, 0))
        let fits = room.width / shown > room.height
        let width = (fits ? room.height * shown : room.width).rounded()
        let height = (fits ? room.height : room.width / shown).rounded()
        image
            .resizable()
            .aspectRatio(aspect, contentMode: .fill)
            .frame(width: width, height: height, alignment: aspect < shown ? .top : .center)
            .clipShape(.rect(cornerRadius: CardMeasure.pictureRadius))
            .overlay {
                RoundedRectangle(cornerRadius: CardMeasure.pictureRadius)
                    .inset(by: -CardMeasure.pictureRing)
                    .strokeBorder(.black.opacity(CardMeasure.pictureRingOpacity), lineWidth: CardMeasure.pictureRing)
            }
            .overlay(alignment: .bottomTrailing) {
                if let duration {
                    duration
                        .font(.system(size: CardMeasure.badgeText))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, CardMeasure.badgePadding)
                        .frame(height: CardMeasure.badgeHeight)
                        .background(.black.opacity(CardMeasure.badgeOpacity), in: .capsule)
                        .padding(CardMeasure.badgeInset)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: CardMeasure.pictureRadius)
                    .fill(.background)
                    .shadow(
                        color: .black.opacity(CardMeasure.pictureShadowOpacity),
                        radius: CardMeasure.pictureShadowBlur / 2, y: CardMeasure.pictureShadowDrop)
            }
            .position(
                x: ((mat.width - width) / 2).rounded() + width / 2,
                y: ((mat.height - height) / 2).rounded() + height / 2)
    }
}

/// An event's day as a calendar's page in the mat's middle: the month in red over the day, and a line under it.
private struct CardCalendar: View {
    let month: Text
    let day: Text
    let line: Text?
    let mat: CGSize

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            page.position(x: mat.width / 2, y: mat.height / 2)
            if let line {
                MatLine(text: line, top: mat.height / 2 + CardMeasure.underTile, mat: mat)
            }
        }
    }

    private var page: some View {
        let shape = RoundedRectangle(cornerRadius: CardMeasure.tileRadius)
        return ZStack(alignment: .top) {
            month
                .textCase(.uppercase)
                .font(.system(size: CardMeasure.monthText, weight: .semibold))
                .tracking(CardMeasure.monthTracking)
                .foregroundStyle(ColorAsset.dateRed.color)
                .lineLimit(1)
                .frame(width: CardMeasure.tile.width, height: CardMeasure.monthHeight)
                .offset(y: CardMeasure.monthTop)
            day
                .font(.system(size: CardMeasure.dayText))
                .monospacedDigit()
                .tracking(CardMeasure.dayTracking)
                .foregroundStyle(DesignColor.text)
                .lineLimit(1)
                .frame(width: CardMeasure.tile.width, height: CardMeasure.dayHeight)
                .offset(y: CardMeasure.dayTop)
        }
        .frame(width: CardMeasure.tile.width, height: CardMeasure.tile.height, alignment: .top)
        .background(DesignColor.sheet, in: shape)
        .overlay {
            shape.inset(by: -CardMeasure.tileRing)
                .strokeBorder(DesignColor.lineStrong, lineWidth: CardMeasure.tileRing)
        }
        .background {
            shape.fill(DesignColor.sheet)
                .shadow(
                    color: .black.opacity(CardMeasure.tileShadowOpacity), radius: CardMeasure.tileShadowBlur / 2,
                    y: CardMeasure.tileShadowDrop)
        }
    }
}

/// The type's icon in the mat's middle, in the tertiary color, and at most one fact under it.
private struct CardIcon: View {
    let icon: String?
    let fact: Text?
    let mat: CGSize

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            glyph
                .foregroundStyle(DesignColor.textTertiary)
                .frame(width: CardMeasure.glyph, height: CardMeasure.glyph)
                .position(x: mat.width / 2, y: mat.height / 2)
            if let fact {
                MatLine(
                    text: fact.monospacedDigit().tracking(CardMeasure.factTracking),
                    top: mat.height / 2 + CardMeasure.underGlyph, mat: mat)
            }
        }
    }

    @ViewBuilder private var glyph: some View {
        if let image = icon.flatMap(MarfaIcon.image(for:)) ?? MarfaIcon.image(for: CardMeasure.noIcon) {
            Image(nsImage: image).renderingMode(.template).resizable()
        }
    }
}

/// One line on the mat itself, centred, 8 in from its sides, cut with an ellipsis.
private struct MatLine: View {
    let text: Text
    let top: CGFloat
    let mat: CGSize

    var body: some View {
        text
            .font(.system(size: CardMeasure.matText))
            .foregroundStyle(DesignColor.textSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: max(mat.width - 2 * CardMeasure.matTextInset, 0), height: CardMeasure.matLine)
            .offset(x: CardMeasure.matTextInset, y: top)
            .frame(width: mat.width, height: mat.height, alignment: .topLeading)
    }
}

/// The start of an item's text on a white sheet that runs off the foot of the mat.
private struct CardSheet: View {
    let task: CardTask?
    let blocks: [CardFace.Block]
    let mat: CGSize

    var body: some View {
        let sides = (mat.width * CardMeasure.sheetSides).rounded()
        let top = (mat.height * CardMeasure.sheetTop).rounded()
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: CardMeasure.sheetRadius, topTrailingRadius: CardMeasure.sheetRadius)
        VStack(alignment: .leading, spacing: 0) {
            if let task { TaskLine(task: task) }
            ForEach(blocks.indices, id: \.self) { index in
                SheetBlock(block: blocks[index])
                    .padding(.top, gap(before: index))
            }
        }
        .font(.system(size: CardMeasure.sheetText))
        .lineHeight(.exact(points: CardMeasure.sheetLine))
        .foregroundStyle(DesignColor.textSecondary)
        .padding(CardMeasure.sheetPadding)
        // One point past the mat's foot, so the sheet's edge never shows there.
        .frame(width: max(mat.width - 2 * sides, 0), height: max(mat.height - top + 1, 0), alignment: .topLeading)
        // The mat clips the words that run off its foot. Clipping to this shape as well would draw
        // `xmark.circle` almost white.
        .background(ColorAsset.cardSheet.color, in: shape)
        .overlay {
            shape.inset(by: -Spacing.hairline).strokeBorder(ColorAsset.cardSheetEdge.color, lineWidth: Spacing.hairline)
        }
        .offset(x: sides, y: top)
        .frame(width: mat.width, height: mat.height, alignment: .topLeading)
    }

    /// The space above a block: a heading after words, and a paragraph after a paragraph, stand a little apart.
    private func gap(before index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        return switch (blocks[index - 1].kind, blocks[index].kind) {
        case (.paragraph, .heading), (.listItem, .heading), (.paragraph, .paragraph): CardMeasure.blockGap
        default: 0
        }
    }
}

private struct SheetBlock: View {
    let block: CardFace.Block

    var body: some View {
        switch block.kind {
        case .heading:
            Text(verbatim: block.text)
                .fontWeight(.semibold)
                .foregroundStyle(DesignColor.text)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph:
            Text(verbatim: block.text)
                .fixedSize(horizontal: false, vertical: true)
        case .listItem:
            Text(verbatim: block.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, CardMeasure.bulletIndent)
                .overlay(alignment: .topLeading) {
                    Circle()
                        .fill(DesignColor.textTertiary)
                        .frame(width: CardMeasure.bullet, height: CardMeasure.bullet)
                        .offset(x: 1, y: CardMeasure.sheetLine / 2 - 1)
                }
        }
    }
}

/// A task's chip, the group's symbol and the type's word, then its date.
private struct TaskLine: View {
    let task: CardTask

    var body: some View {
        HStack(spacing: CardMeasure.chipLineGap) {
            HStack(spacing: CardMeasure.chipGap) {
                Image(symbol: symbol)
                    .font(.system(size: CardMeasure.chipSymbolPoints))
                    .frame(width: CardMeasure.chipSymbol, height: CardMeasure.chipSymbol)
                    .foregroundStyle(symbolStyle)
                task.word.foregroundStyle(DesignColor.text)
            }
            .padding(.leading, CardMeasure.chipLeading)
            .padding(.trailing, CardMeasure.chipTrailing)
            .frame(height: CardMeasure.chipHeight)
            .background(ColorAsset.cardChip.color, in: .capsule)
            // A status word is short, so the chip keeps all of it and the date gives way.
            .fixedSize()
            if let date = task.date {
                date.foregroundStyle(task.isLate ? ColorAsset.dateRed.color : DesignColor.textSecondary)
            }
        }
        .lineLimit(1)
        // The sheet's line height would set the words high in the chip; their own centres them.
        .lineHeight(nil)
        .frame(height: CardMeasure.chipHeight)
        .padding(.top, CardMeasure.chipAbove)
        .padding(.bottom, CardMeasure.chipBelow)
    }

    private var symbol: Symbol {
        switch task.group {
        case .notStarted: .taskNotStarted
        case .inProgress: .taskInProgress
        case .completed: .taskCompleted
        case .canceled: .taskCanceled
        }
    }

    private var symbolStyle: AnyShapeStyle {
        switch task.group {
        case .inProgress, .completed: AnyShapeStyle(.accent)
        case .notStarted, .canceled: AnyShapeStyle(DesignColor.textTertiary)
        }
    }
}

#if DEBUG
struct GalleryCardGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.gutter) {
            HStack(alignment: .top, spacing: Spacing.gutter) {
                GalleryCard(
                    Text(verbatim: "Kitchen refit: what we agreed"), type: Text(verbatim: "Note"),
                    time: Text(verbatim: "09:14"), face: .sheet(task: nil, blocks: Self.note))
                GalleryCard(
                    Text(verbatim: "112: The case for boring technology"), type: Text(verbatim: "Podcast Episode"),
                    time: Text(verbatim: "17:44"), isSelected: true,
                    face: .picture(Self.picture, aspect: 1, duration: Text(verbatim: "48:10")))
                GalleryCard(
                    Text(verbatim: "Plan the Porto weekend"), type: Text(verbatim: "Task"),
                    time: Text(verbatim: "07:41"),
                    face: .sheet(
                        task: CardTask(
                            .inProgress, word: Text(verbatim: "In Progress"), date: Text(verbatim: "Due 17 Dec"),
                            isLate: true),
                        blocks: [CardFace.Block(.paragraph, "Book the 09:12 train before the prices go up.")]))
            }
            HStack(alignment: .top, spacing: Spacing.gutter) {
                GalleryCard(
                    Text(verbatim: "Dentist"), type: Text(verbatim: "Event"), time: Text(verbatim: "07:05"),
                    face: .calendar(
                        month: Text(verbatim: "Jan"), day: Text(verbatim: "6"), line: Text(verbatim: "Wed 10:30")))
                GalleryCard(
                    Text(verbatim: "Untitled"), isUntitled: true, type: Text(verbatim: "Archive"),
                    time: Text(verbatim: "16:20"), face: .icon(nil, fact: Text(verbatim: "ZIP")))
                GalleryCard(
                    Text(verbatim: "Odile Marchetti"), type: Text(verbatim: "Person"), time: Text(verbatim: "15:01"),
                    face: .icon("lucide:user", fact: nil))
            }
            HStack(alignment: .top, spacing: Spacing.gutter) {
                task(.notStarted, "Not Started", date: "Due 9 Jan")
                task(.completed, "Completed", date: "12 Dec")
                task(.canceled, "Canceled", date: nil)
                    .environment(\.selectionIsActive, false)
            }
        }
        .frame(width: 3 * 192 + 2 * Spacing.gutter)
        .padding(Spacing.gutter)
        .background(DesignColor.sheet)
    }

    private func task(_ group: CardTask.Group, _ word: String, date: String?) -> some View {
        GalleryCard(
            Text(verbatim: "Renew passport"), type: Text(verbatim: "Task"), time: Text(verbatim: "08:12"),
            isSelected: group == .canceled,
            face: .sheet(
                task: CardTask(group, word: Text(verbatim: word), date: date.map { Text(verbatim: $0) }),
                blocks: [
                    CardFace.Block(
                        .paragraph,
                        "Photos from the booth on Rua Augusta. The old passport goes in the envelope too.")
                ]))
    }

    private static let note = [
        CardFace.Block(.heading, "Budget"), CardFace.Block(.listItem, "Worktop: oak, not quartz"),
        CardFace.Block(.listItem, "The sink stays where it is"), CardFace.Block(.heading, "Dates"),
        CardFace.Block(.paragraph, "The builder starts on 12 January and needs the old units out by the 9th."),
    ]

    private static var picture: Image {
        let image = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { rect in
            NSColor.systemOrange.setFill()
            rect.fill()
            return true
        }
        return Image(nsImage: image)
    }
}

#Preview("Light") {
    GalleryCardGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    GalleryCardGallery().preferredColorScheme(.dark)
}
#endif
