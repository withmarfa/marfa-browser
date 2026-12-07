import BrowserCore
import BrowserDesign
import SwiftUI

/// A short passage drawn with the person's font, code font, size and page width, so a choice can be judged as it is made.
struct EditorSample: View {
    let font: String
    let codeFont: String
    let size: Int
    let width: EditorPageWidth

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            Text(Words.sampleHeading)
                .font(text(size: Double(size) * 1.4).weight(.bold))
            Text(Words.sampleSentence)
                .font(text(size: Double(size)))
                .lineSpacing(Double(size) * 0.3)
            Text(Words.sampleCode)
                .font(code(size: Double(size) * 0.9))
                .padding(.horizontal, Spacing.step6)
                .padding(.vertical, Spacing.tight)
                .background(DesignColor.desk, in: .rect(cornerRadius: Radius.row))
        }
        .foregroundStyle(DesignColor.text)
        .frame(maxWidth: width.points, alignment: .leading)
        .padding(Spacing.textEdge)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Words.sample)
    }

    private func text(size: Double) -> Font {
        font == AppPreferences.systemFont ? .system(size: size) : .custom(font, size: size)
    }

    private func code(size: Double) -> Font {
        codeFont == AppPreferences.systemFont ? .system(size: size, design: .monospaced) : .custom(codeFont, size: size)
    }
}
