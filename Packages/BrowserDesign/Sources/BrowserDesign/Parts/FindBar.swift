import SwiftUI

/// What the find bar says of its search, after the field.
public enum FindCount: Equatable, Sendable {
    /// Nothing yet: the field is empty, or the page has not answered the words in it.
    case waiting
    /// The matches of the words in the field, and which of them is selected, from 1, or 0 for none. With
    /// `totalIsAtLeast`, the page stopped counting at `total`, so it holds at least that many.
    case found(current: Int, total: Int, totalIsAtLeast: Bool = false)
    /// The page holds no text to search, as a scanned PDF does.
    case noText

    /// What the bar reads, or `nil` while it waits.
    var reading: LocalizedStringResource? {
        switch self {
        case .waiting: nil
        case .found(_, 0, _): Words.noMatches.text
        case .found(0, let total, let atLeast): atLeast ? Words.matchCountAtLeast(total) : Words.matchCount(total)
        case .found(let current, let total, let atLeast):
            atLeast ? Words.match(current, ofAtLeast: total) : Words.match(current, of: total)
        case .noText: Words.noTextToFind.text
        }
    }
}

/// The find bar: one floating capsule at the top of a page, with the words to find, how many the page holds, the
/// previous and next match, and Close.
///
/// Return goes to the next match, Shift-Return to the previous one, and Escape or Close closes the bar. A page shows it
/// for Edit > Find, because neither the editor's web view nor the system's PDF view offers the system's find bar on
/// the Mac.
public struct FindBar: View {
    @Binding private var query: String
    private let count: FindCount
    private let focusRequest: Int
    private let next: @MainActor () -> Void
    private let previous: @MainActor () -> Void
    private let close: @MainActor () -> Void

    /// Creates the bar.
    ///
    /// - Parameters:
    ///   - query: The words to find.
    ///   - count: What the page found of them.
    ///   - focusRequest: A number that changes each time the field must take the keyboard, as when Find is chosen
    ///     again while the bar shows.
    ///   - next: Selects the next match.
    ///   - previous: Selects the previous match.
    ///   - close: Closes the bar.
    public init(
        query: Binding<String>, count: FindCount, focusRequest: Int, next: @escaping @MainActor () -> Void,
        previous: @escaping @MainActor () -> Void, close: @escaping @MainActor () -> Void
    ) {
        self._query = query
        self.count = count
        self.focusRequest = focusRequest
        self.next = next
        self.previous = previous
        self.close = close
    }

    public var body: some View {
        HStack(spacing: Spacing.tight) {
            SymbolIcon(.search, size: IconSize.barNavigation)
                .foregroundStyle(DesignColor.textTertiary)
                .padding(.trailing, Spacing.step6)
            TextField(text: $query, prompt: Text(Words.find).foregroundStyle(DesignColor.textTertiary)) {
                Text(Words.find)
            }
            .textFieldStyle(.plain)
            .takesKeyboard(once: focusRequest, selectsText: true)
            .scaledFrame(width: ControlWidth.choice)
            .onSubmit(next)
            .onKeyPress(.return, phases: .down) { press in
                guard press.modifiers.contains(.shift) else { return .ignored }
                previous()
                return .handled
            }
            .onExitCommand(perform: close)
            reading.scaledFrame(minWidth: ColumnWidth.count, alignment: .trailing)
            BarButton(.chevronUp, name: Text(Words.findPrevious), iconSize: IconSize.smallButton, action: previous)
                .disabled(!canStep)
            BarButton(.chevronDown, name: Text(Words.findNext), iconSize: IconSize.smallButton, action: next)
                .disabled(!canStep)
            BarRule()
            BarButton(.close, .close, iconSize: IconSize.smallButton, action: close)
        }
        .padding(.leading, Spacing.step12)
        .padding(.trailing, Spacing.step6)
        .scaledFrame(height: PartSize.bottomBar)
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .lineLimit(1)
        .fixedSize()
        .floatingSurface(in: Capsule(), shadow: .bar)
        // VoiceOver reads the field, not the reading beside it, so the reading is spoken as it changes.
        .onChange(of: count) { _, count in
            if let words = count.reading { AccessibilityNotification.Announcement(String(localized: words)).post() }
        }
    }

    private var canStep: Bool {
        if case .found(_, let total, _) = count { return total > 0 }
        return false
    }

    @ViewBuilder private var reading: some View {
        if let words = count.reading {
            BarReading(Text(words))
        } else {
            // Holds the reading's width, so the bar keeps its size while the page answers.
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

#if DEBUG
struct FindBarGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            FindBar(query: .constant(""), count: .waiting, focusRequest: 0, next: {}, previous: {}, close: {})
            FindBar(
                query: .constant("tram"), count: .found(current: 3, total: 12), focusRequest: 0, next: {},
                previous: {}, close: {})
            FindBar(
                query: .constant("tram"), count: .found(current: 0, total: 12), focusRequest: 0, next: {},
                previous: {}, close: {})
            FindBar(
                query: .constant("a"), count: .found(current: 3, total: 10000, totalIsAtLeast: true), focusRequest: 0,
                next: {}, previous: {}, close: {})
            FindBar(
                query: .constant("a"), count: .found(current: 0, total: 10000, totalIsAtLeast: true), focusRequest: 0,
                next: {}, previous: {}, close: {})
            FindBar(
                query: .constant("azulejo"), count: .found(current: 0, total: 0), focusRequest: 0, next: {},
                previous: {}, close: {})
            FindBar(query: .constant("invoice"), count: .noText, focusRequest: 0, next: {}, previous: {}, close: {})
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") {
    FindBarGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    FindBarGallery().preferredColorScheme(.dark)
}
#endif
