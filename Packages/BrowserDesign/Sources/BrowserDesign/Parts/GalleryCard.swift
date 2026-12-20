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
    /// A place's map, filling the mat inside the inset a picture has, with a pin at its middle.
    case map(Image)
    /// A document's first page as the Mac draws it, on a sheet, from its top.
    case page(Image)
    /// A table's first rows as a spreadsheet, with numbered blank rows down to the mat's foot.
    case table(Table)
    /// A conversation's last messages on a sheet, oldest first.
    case conversation([Message])
    /// A collection as a stack: its first member's face on the front sheet, and `behind` plain sheets behind it.
    indirect case stack(CardFace, behind: Int)

    /// The size of a map on a mat `width` wide, alone or at the front of a stack, so it can be drawn at that size.
    public static func mapSize(matWidth width: CGFloat, inStack: Bool) -> CGSize {
        let mat = CGSize(width: width, height: width / CardMeasure.ratio)
        return (inStack ? CardMeasure.stackBox(mat) : CardMeasure.pictureBox(mat)).size
    }

    /// The start of a table: its columns and the cells of its first rows, as words.
    public struct Table: Hashable, Sendable {
        public struct Column: Hashable, Sendable {
            public var name: String
            /// Whether the column holds numbers, which are set to its right.
            public var isNumber: Bool

            public init(_ name: String, isNumber: Bool = false) {
                self.name = name
                self.isNumber = isNumber
            }
        }

        public var columns: [Column]
        /// Each row's cells, in the order of `columns`.
        public var rows: [[String]]

        public init(columns: [Column], rows: [[String]]) {
            self.columns = columns
            self.rows = rows
        }
    }

    /// One message of a conversation: who wrote it, and what it says on one line.
    public struct Message: Hashable, Sendable {
        public var author: String
        public var text: String

        public init(author: String, text: String) {
            self.author = author
            self.text = text
        }
    }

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
    var day: Text?
    var isLate: Bool

    /// Creates a task's status.
    ///
    /// - Parameters:
    ///   - group: The status word's group.
    ///   - word: The type's own word for the status, such as `In Progress`.
    ///   - date: When it is due while open, such as `Due 17 Jan`, or the day it was completed.
    ///   - day: The date alone, such as `17 Jan`, which a narrow card shows where `date` does not fit.
    ///   - isLate: Whether the day it is due has passed, so that the date is drawn in red, and a mark shows where
    ///     no date fits.
    public init(_ group: Group, word: Text, date: Text? = nil, day: Text? = nil, isLate: Bool = false) {
        self.group = group
        self.word = word
        self.date = date
        self.day = day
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

    /// A spreadsheet's sheet: its inset at the sides and the top, and the measures of its grid.
    static let tableSides: CGFloat = 12
    static let tableTop: CGFloat = 15
    static let rowHeight: CGFloat = 13
    static let rowNumberWidth: CGFloat = 14
    static let cellPadding: CGFloat = 4
    static let columnNarrowest: CGFloat = 24
    static let columnWidest: CGFloat = 64

    static let messageGap: CGFloat = 3

    /// The box a stack's front sheet holds a picture, a map or an icon in: in from the sheet's top and sides, and the
    /// sheet left under it.
    static let stackBoxTop: CGFloat = 9
    static let stackBoxSides: CGFloat = 10
    static let stackBoxUnder: CGFloat = 9
    /// How the sheets behind a stack's front sheet turn about their foot, and how far each is raised.
    static let behind: [(degrees: Double, raised: CGFloat)] = [(-3, 2), (2, 4)]

    static let pinHead: CGFloat = 15
    static let pinHeight: CGFloat = 21
    static let pinDot: CGFloat = 5
    static let pinShadowOpacity = 0.25
    static let pinShadowBlur: CGFloat = 2

    static let glyph: CGFloat = 26
    static let matText: CGFloat = 11
    static let matLine: CGFloat = 14
    static let matTextInset: CGFloat = 8
    static let factTracking: CGFloat = 0.22
    /// How far under the mat's middle the line under the calendar starts, and the fact under an icon.
    static let underTile: CGFloat = 28 + 8
    static let underGlyph: CGFloat = 13 + 8

    static let noIcon = "lucide:square-dashed"

    /// The sheet that words, a page and a conversation are drawn on, which runs one point past the mat's foot so its
    /// edge never shows there.
    static func sheet(_ mat: CGSize) -> CGRect {
        let sides = (mat.width * sheetSides).rounded()
        let top = (mat.height * sheetTop).rounded()
        return CGRect(x: sides, y: top, width: max(mat.width - 2 * sides, 0), height: max(mat.height - top + 1, 0))
    }

    /// A spreadsheet's sheet, wider than one of words so more columns show.
    static func tableSheet(_ mat: CGSize) -> CGRect {
        CGRect(
            x: tableSides, y: tableTop, width: max(mat.width - 2 * tableSides, 0),
            height: max(mat.height - tableTop + 1, 0))
    }

    /// The box a picture or a map fills on the mat.
    static func pictureBox(_ mat: CGSize) -> CGRect {
        CGRect(
            x: pictureInset, y: pictureInset, width: max(mat.width - 2 * pictureInset, 0),
            height: max(mat.height - 2 * pictureInset, 0))
    }

    /// The box on a stack's front sheet that holds a picture, a map or an icon.
    static func stackBox(_ mat: CGSize) -> CGRect {
        let sheet = sheet(mat)
        return CGRect(
            x: sheet.minX + stackBoxSides, y: sheet.minY + stackBoxTop,
            width: max(sheet.width - 2 * stackBoxSides, 0),
            height: max(mat.height - sheet.minY - stackBoxTop - stackBoxUnder, 0))
    }
}

/// The mat's face at the mat's size.
struct CardFaceView: View {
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
        case .map(let image):
            CardMap(image: image, box: CardMeasure.pictureBox(size))
        case .page(let image):
            CardPage(image: image, mat: size)
        case .table(let table):
            CardTable(table: table, mat: size)
        case .conversation(let messages):
            CardConversation(messages: messages, mat: size)
        case .stack(let front, let behind):
            CardStack(front: front, behind: behind, mat: size)
        }
    }
}

/// A picture whole and centred in its box, which on the mat is 12 in on every side; a taller one than 3 by 4 is cut from
/// its top, and a wider one than 2 by 1 from its middle.
private struct CardPicture: View {
    let image: Image
    let aspect: CGFloat
    let duration: Text?
    var box: CGRect?
    let mat: CGSize

    var body: some View {
        let shown = min(max(aspect, CardMeasure.tallest), CardMeasure.widest)
        let box = box ?? CardMeasure.pictureBox(mat)
        let room = box.size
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
                x: box.minX + ((room.width - width) / 2).rounded() + width / 2,
                y: box.minY + ((room.height - height) / 2).rounded() + height / 2)
    }
}

/// A map filling its box, with the pin's point at its middle.
private struct CardMap: View {
    let image: Image
    let box: CGRect

    var body: some View {
        image
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: box.width, height: box.height)
            .clipShape(.rect(cornerRadius: CardMeasure.pictureRadius))
            .overlay {
                RoundedRectangle(cornerRadius: CardMeasure.pictureRadius)
                    .inset(by: -CardMeasure.pictureRing)
                    .strokeBorder(.black.opacity(CardMeasure.pictureRingOpacity), lineWidth: CardMeasure.pictureRing)
            }
            .overlay {
                MapPin().offset(y: -CardMeasure.pinHeight / 2)
            }
            .position(x: box.midX, y: box.midY)
    }
}

/// A map's red pin: a round head with a white dot, narrowing to its point at the foot.
private struct MapPin: View {
    var body: some View {
        PinShape()
            .fill(ColorAsset.cardPin.color)
            .overlay(alignment: .top) {
                Circle()
                    .fill(.white)
                    .frame(width: CardMeasure.pinDot, height: CardMeasure.pinDot)
                    .padding(.top, (CardMeasure.pinHead - CardMeasure.pinDot) / 2)
            }
            .frame(width: CardMeasure.pinHead, height: CardMeasure.pinHeight)
            .shadow(
                color: .black.opacity(CardMeasure.pinShadowOpacity), radius: CardMeasure.pinShadowBlur / 2, y: 1)
    }
}

private struct PinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        let centre = CGPoint(x: rect.midX, y: rect.minY + radius)
        let tip = CGPoint(x: rect.midX, y: rect.maxY)
        // The sides leave the head where they meet it as tangents from the point.
        let turn = acos(radius / (tip.y - centre.y))
        let side = { (angle: Double) in
            CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
        }
        let point = Path { path in
            path.move(to: tip)
            path.addLine(to: side(.pi / 2 - turn))
            path.addLine(to: side(.pi / 2 + turn))
            path.closeSubpath()
        }
        return Path(ellipseIn: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.width)).union(point)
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

/// A white sheet at `rect` on the mat, holding the view it modifies at its top leading corner.
///
/// The mat clips what runs off its foot.
private struct OnSheet: ViewModifier {
    let rect: CGRect
    let mat: CGSize

    static let shape = UnevenRoundedRectangle(
        topLeadingRadius: CardMeasure.sheetRadius, topTrailingRadius: CardMeasure.sheetRadius)

    func body(content: Content) -> some View {
        content
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .background(ColorAsset.cardSheet.color, in: Self.shape)
            .overlay {
                Self.shape.inset(by: -Spacing.hairline)
                    .strokeBorder(ColorAsset.cardSheetEdge.color, lineWidth: Spacing.hairline)
            }
            .offset(x: rect.minX, y: rect.minY)
            .frame(width: mat.width, height: mat.height, alignment: .topLeading)
    }
}

extension View {
    fileprivate func onSheet(_ rect: CGRect, mat: CGSize) -> some View {
        modifier(OnSheet(rect: rect, mat: mat))
    }
}

/// The start of an item's text on a white sheet that runs off the foot of the mat.
private struct CardSheet: View {
    let task: CardTask?
    let blocks: [CardFace.Block]
    let mat: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let task { TaskLine(task: task) }
            ForEach(blocks.indices, id: \.self) { index in
                SheetBlock(block: blocks[index])
                    .padding(.top, gap(before: index))
            }
        }
        .sheetText()
        .padding(CardMeasure.sheetPadding)
        // Clipping the words to the sheet's shape would draw `xmark.circle` almost white.
        .onSheet(CardMeasure.sheet(mat), mat: mat)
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

extension View {
    /// The words of a sheet: the sheet's size and line, in the secondary color.
    fileprivate func sheetText() -> some View {
        font(.system(size: CardMeasure.sheetText))
            .lineHeight(.exact(points: CardMeasure.sheetLine))
            .foregroundStyle(DesignColor.textSecondary)
    }
}

/// A document's first page across the whole width of a sheet, from its top.
private struct CardPage: View {
    let image: Image
    let mat: CGSize

    var body: some View {
        let sheet = CardMeasure.sheet(mat)
        image
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: sheet.width)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: sheet.width, height: sheet.height, alignment: .top)
            .clipShape(OnSheet.shape)
            .onSheet(sheet, mat: mat)
    }
}

/// A conversation's last messages on a sheet, oldest first: as many of the newest as the mat shows whole, or the
/// newest alone, cut at the foot.
private struct CardConversation: View {
    let messages: [CardFace.Message]
    let mat: CGSize

    var body: some View {
        let sheet = CardMeasure.sheet(mat)
        let room = CGSize(
            width: max(sheet.width - CardMeasure.sheetPadding.leading - CardMeasure.sheetPadding.trailing, 0),
            height: max(mat.height - sheet.minY - CardMeasure.sheetPadding.top, 0))
        ViewThatFits(in: .vertical) {
            ForEach(0..<messages.count, id: \.self) { first in
                lines(from: first)
            }
        }
        .frame(width: room.width, height: room.height, alignment: .topLeading)
        .sheetText()
        .padding(CardMeasure.sheetPadding)
        .onSheet(sheet, mat: mat)
    }

    private func lines(from first: Int) -> some View {
        VStack(alignment: .leading, spacing: CardMeasure.messageGap) {
            ForEach(first..<messages.count, id: \.self) { index in
                Text(line(messages[index])).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func line(_ message: CardFace.Message) -> AttributedString {
        var author = AttributedString(message.author)
        author.font = .system(size: CardMeasure.sheetText, weight: .semibold)
        author.foregroundColor = DesignColor.text
        return author + AttributedString(" " + message.text)
    }
}

/// A table's first rows as a spreadsheet: a gray header row of its columns' names, the rows' numbers down the leading
/// edge, a hairline on every cell, and numbered blank rows down to the mat's foot.
///
/// Columns past the sheet's edge are cut there.
private struct CardTable: View {
    let table: CardFace.Table
    let mat: CGSize

    var body: some View {
        let sheet = CardMeasure.tableSheet(mat)
        let widths = Self.widths(of: table, in: sheet.width - CardMeasure.rowNumberWidth)
        // A mat with no height yet, as while a page opens over the gallery, has room for no row.
        let rows = Int((max(sheet.height - CardMeasure.rowHeight, 0) / CardMeasure.rowHeight).rounded(.up))
        VStack(alignment: .leading, spacing: 0) {
            line(number: nil, cells: table.columns.map(\.name), widths: widths)
                .fontWeight(.medium)
                .background(ColorAsset.cardChip.color)
            ForEach(0..<rows, id: \.self) { index in
                line(number: index + 1, cells: index < table.rows.count ? table.rows[index] : [], widths: widths)
            }
        }
        .font(.system(size: CardMeasure.sheetText))
        .lineLimit(1)
        .frame(width: sheet.width, height: sheet.height, alignment: .topLeading)
        .clipShape(OnSheet.shape)
        .onSheet(sheet, mat: mat)
    }

    private func line(number: Int?, cells: [String], widths: [CGFloat]) -> some View {
        HStack(spacing: 0) {
            cell(number.map(String.init) ?? "", width: CardMeasure.rowNumberWidth, alignment: .center)
                .foregroundStyle(DesignColor.textTertiary)
                .background(ColorAsset.cardChip.color)
            ForEach(widths.indices, id: \.self) { column in
                cell(
                    column < cells.count ? cells[column] : "", width: widths[column],
                    alignment: table.columns[column].isNumber ? .trailing : .leading
                )
                .foregroundStyle(number == nil ? DesignColor.textSecondary : DesignColor.text)
            }
        }
        .frame(height: CardMeasure.rowHeight)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func cell(_ words: String, width: CGFloat, alignment: Alignment) -> some View {
        Text(verbatim: words)
            .truncationMode(.tail)
            .padding(.horizontal, CardMeasure.cellPadding)
            .frame(width: width, height: CardMeasure.rowHeight, alignment: alignment)
            .overlay(alignment: .trailing) { Rectangle().fill(DesignColor.line).frame(width: Spacing.hairline) }
            .overlay(alignment: .bottom) { Rectangle().fill(DesignColor.line).frame(height: Spacing.hairline) }
    }

    /// Each column as wide as its longest words, between the narrowest and widest a column is drawn, and all of them
    /// widened alike to fill the sheet when they would leave room at its edge.
    static func widths(of table: CardFace.Table, in room: CGFloat) -> [CGFloat] {
        let font = NSFont.systemFont(ofSize: CardMeasure.sheetText)
        let widths = table.columns.indices.map { column in
            let longest =
                ([table.columns[column].name] + table.rows.compactMap { $0.indices.contains(column) ? $0[column] : nil })
                .max { $0.count < $1.count } ?? ""
            let words = (longest as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
            return min(max(words + 2 * CardMeasure.cellPadding, CardMeasure.columnNarrowest), CardMeasure.columnWidest)
        }
        let total = widths.reduce(0, +)
        guard total > 0, total < room else { return widths }
        return widths.map { ($0 * room / total).rounded(.down) }
    }
}

/// A collection as a stack: plain sheets turned behind the front sheet, which holds its first member's face.
///
/// Words, a page, a table and a conversation are their own front sheet. A picture or a map sits in a box at the top of
/// a plain sheet; an icon or an event's day is centred in the same box.
private struct CardStack: View {
    let front: CardFace
    let behind: Int
    let mat: CGSize

    var body: some View {
        let sheet: CGRect = if case .table = front { CardMeasure.tableSheet(mat) } else { CardMeasure.sheet(mat) }
        ZStack(alignment: .topLeading) {
            ForEach(Array(CardMeasure.behind.prefix(behind).enumerated()).reversed(), id: \.offset) { _, turn in
                Color.clear
                    .onSheet(sheet, mat: mat)
                    .rotationEffect(.degrees(turn.degrees), anchor: .bottom)
                    .offset(y: -turn.raised)
            }
            frontSheet(sheet)
        }
    }

    @ViewBuilder private func frontSheet(_ sheet: CGRect) -> some View {
        let box = CardMeasure.stackBox(mat)
        switch front {
        case .sheet, .page, .table, .conversation:
            CardFaceView(face: front, size: mat)
        case .picture(let image, let aspect, let duration):
            ZStack(alignment: .topLeading) {
                Color.clear.onSheet(sheet, mat: mat)
                CardPicture(image: image, aspect: aspect, duration: duration, box: box, mat: mat)
            }
        case .map(let image):
            ZStack(alignment: .topLeading) {
                Color.clear.onSheet(sheet, mat: mat)
                CardMap(image: image, box: box)
            }
        case .icon, .calendar:
            ZStack(alignment: .topLeading) {
                Color.clear.onSheet(sheet, mat: mat)
                CardFaceView(face: front, size: box.size)
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
            }
        case .blank, .stack:
            Color.clear.onSheet(sheet, mat: mat)
        }
    }
}

/// A task's chip, the group's symbol and the type's word, then its date.
///
/// Where the date does not fit, the line shows the date alone, then the chip alone, with a mark after it for a task
/// that is late.
private struct TaskLine: View {
    let task: CardTask

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(showing: task.date)
            if let day = task.day { line(showing: day) }
            line(showing: nil)
        }
        .lineLimit(1)
        // The sheet's line height would set the words high in the chip; their own centres them.
        .lineHeight(nil)
        .frame(height: CardMeasure.chipHeight)
        .padding(.top, CardMeasure.chipAbove)
        .padding(.bottom, CardMeasure.chipBelow)
    }

    private func line(showing date: Text?) -> some View {
        HStack(spacing: CardMeasure.chipLineGap) {
            chip
            if let date {
                date.foregroundStyle(task.isLate ? ColorAsset.dateRed.color : DesignColor.textSecondary)
            } else if task.isLate {
                Image(symbol: .overdue)
                    .font(.system(size: CardMeasure.chipSymbolPoints))
                    .frame(width: CardMeasure.chipSymbol, height: CardMeasure.chipSymbol)
                    .foregroundStyle(ColorAsset.dateRed.color)
            }
        }
    }

    private var chip: some View {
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
            // A narrow card shows the date alone, then the chip with a mark for a late task.
            HStack(alignment: .top, spacing: Spacing.gutter) {
                ForEach([CGFloat(176), 150, 128], id: \.self) { width in
                    task(.inProgress, "In Progress", date: "Due 17 Dec", day: "17 Dec", isLate: true)
                        .frame(width: width)
                }
            }
            HStack(alignment: .top, spacing: Spacing.gutter) {
                GalleryCard(
                    Text(verbatim: "Mercado de Campo de Ourique"), type: Text(verbatim: "Place"),
                    time: Text(verbatim: "12:40"), face: .map(Self.map))
                GalleryCard(
                    Text(verbatim: "Tenancy agreement 2026.pdf"), type: Text(verbatim: "File"),
                    time: Text(verbatim: "11:20"), face: .page(Self.page))
                GalleryCard(
                    Text(verbatim: "Slow route to Porto"), type: Text(verbatim: "Conversation"),
                    time: Text(verbatim: "18:02"), face: .conversation(Self.messages))
            }
            HStack(alignment: .top, spacing: Spacing.gutter) {
                GalleryCard(
                    Text(verbatim: "Household budget 2026"), type: Text(verbatim: "Table"),
                    time: Text(verbatim: "18:03"), face: .table(Self.budget))
                GalleryCard(
                    Text(verbatim: "Books to lend"), type: Text(verbatim: "Table"), time: Text(verbatim: "21:02"),
                    face: .table(Self.books))
                GalleryCard(
                    Text(verbatim: "Kitchen refit"), type: Text(verbatim: "Collection"), time: Text(verbatim: "09:30"),
                    face: .stack(.sheet(task: nil, blocks: Self.note), behind: 2))
            }
            HStack(alignment: .top, spacing: Spacing.gutter) {
                GalleryCard(
                    Text(verbatim: "Trip to Porto"), type: Text(verbatim: "Collection"), time: Text(verbatim: "16:20"),
                    face: .stack(.picture(Self.picture, aspect: 0.75, duration: nil), behind: 2))
                GalleryCard(
                    Text(verbatim: "Places to eat in Porto"), type: Text(verbatim: "Collection"),
                    time: Text(verbatim: "Thu"), face: .stack(.map(Self.map), behind: 2))
                GalleryCard(
                    Text(verbatim: "Tom and Ana's wedding"), type: Text(verbatim: "Collection"),
                    time: Text(verbatim: "Sat"), face: .stack(.icon("lucide:user", fact: nil), behind: 1))
            }
        }
        .frame(width: 3 * 192 + 2 * Spacing.gutter)
        .padding(Spacing.gutter)
        .background(DesignColor.sheet)
    }

    private func task(
        _ group: CardTask.Group, _ word: String, date: String?, day: String? = nil, isLate: Bool = false
    ) -> some View {
        GalleryCard(
            Text(verbatim: "Renew passport"), type: Text(verbatim: "Task"), time: Text(verbatim: "08:12"),
            isSelected: group == .canceled,
            face: .sheet(
                task: CardTask(
                    group, word: Text(verbatim: word), date: date.map { Text(verbatim: $0) },
                    day: day.map { Text(verbatim: $0) }, isLate: isLate),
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

    private static let messages = [
        CardFace.Message(author: "You", text: "What's the slowest scenic route to Porto?"),
        CardFace.Message(
            author: "Claude",
            text: "The coastal line through Aveiro adds an hour and passes the salt flats. Change at Aveiro for the "
                + "regional train."),
    ]

    private static let budget = CardFace.Table(
        columns: [.init("Item"), .init("Month"), .init("Amount", isNumber: true)],
        rows: [
            ["Rent", "Jan", "1,450.00"], ["Electricity", "Jan", "86.20"], ["Water", "Jan", "31.75"],
            ["Broadband", "Jan", "35.00"], ["Insurance", "Jan", "22.40"], ["Phone", "Jan", "18.00"],
            ["Gym", "Jan", "29.00"], ["Cleaner", "Jan", "60.00"],
        ])

    private static let books = CardFace.Table(
        columns: [.init("Title"), .init("Lent to")],
        rows: [["The Salt Road", "Inês"], ["A Year of Small Rooms", "Rui"], ["Winter Orchard", "Ana"]])

    /// A made-up map: pale blocks between white streets.
    private static var map: Image {
        let image = NSImage(size: NSSize(width: 168, height: 104), flipped: false) { rect in
            NSColor(white: 0.93, alpha: 1).setFill()
            rect.fill()
            NSColor.white.setFill()
            for x in stride(from: 10.0, to: rect.width, by: 34) {
                NSRect(x: x, y: 0, width: 5, height: rect.height).fill()
            }
            for y in stride(from: 8.0, to: rect.height, by: 26) {
                NSRect(x: 0, y: y, width: rect.width, height: 5).fill()
            }
            return true
        }
        return Image(nsImage: image)
    }

    /// A made-up first page: a heading and lines of text on white.
    private static var page: Image {
        let image = NSImage(size: NSSize(width: 120, height: 170), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(white: 0.2, alpha: 1).setFill()
            NSRect(x: 30, y: 12, width: 60, height: 3).fill()
            NSColor(white: 0.75, alpha: 1).setFill()
            for y in stride(from: 26.0, to: rect.height, by: 6) { NSRect(x: 12, y: y, width: 96, height: 2).fill() }
            return true
        }
        return Image(nsImage: image)
    }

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
