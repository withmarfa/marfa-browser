import BrowserCore
import BrowserDesign
import SwiftUI

extension EditorPageWidth {
    /// The column's width in points, from the design's page widths.
    var points: CGFloat {
        switch self {
        case .narrow: PageWidth.narrow.rawValue
        case .standard: PageWidth.reading.rawValue
        case .wide: PageWidth.sound.rawValue
        }
    }

    /// The share of the widest column this width takes.
    var share: CGFloat { points / EditorPageWidth.wide.points }
}

/// A short passage drawn with the person's font, code font, size and page width, on a page on its desk, so a choice can
/// be judged as it is made.
///
/// The page takes the share of the room that the width takes of the widest, so the three widths differ and keep their
/// proportions at any window width.
struct EditorSample: View {
    let font: String
    let codeFont: String
    let size: Int
    let width: EditorPageWidth

    private static let headingSize = TextStyle.title2.pointSize / TextStyle.reading.pointSize
    private static let codeSize = 0.9
    private static let lineRatio = TextStyle.reading.linePoints / TextStyle.reading.pointSize

    var body: some View {
        GeometryReader { proxy in
            PageSheet(width: proxy.size.width * width.share) {
                passage
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: Self.height(for: size))
        .padding(Spacing.step8)
        .background(DesignColor.desk, in: .rect(cornerRadius: Radius.surface))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Words.sample)
    }

    private var passage: some View {
        let body = Double(size)
        return VStack(alignment: .leading, spacing: Spacing.step8) {
            Text(Words.sampleHeading)
                .font(text(size: body * Self.headingSize).weight(.semibold))
            Text(Words.sampleSentence)
                .font(text(size: body))
                .lineSpacing(body * (Self.lineRatio - 1))
            Text(Words.sampleCode)
                .font(code(size: body * Self.codeSize))
                .padding(.horizontal, Spacing.step6)
                .padding(.vertical, Spacing.tight)
                .background(DesignColor.desk, in: .rect(cornerRadius: Radius.row))
        }
        .foregroundStyle(DesignColor.text)
        .padding(Spacing.textEdge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Room for the heading, three lines of text and the code at a size, with the page's margins.
    private static func height(for size: Int) -> CGFloat {
        let body = Double(size)
        let lines = body * (headingSize * lineRatio + 3 * lineRatio + codeSize + 1.2)
        return lines + 2 * Spacing.textEdge + 3 * Spacing.step8
    }

    private func text(size: Double) -> Font {
        font == AppPreferences.systemFont ? .system(size: size) : .custom(font, size: size)
    }

    private func code(size: Double) -> Font {
        codeFont == AppPreferences.systemFont ? .system(size: size, design: .monospaced) : .custom(codeFont, size: size)
    }
}
