import SwiftUI

/// What stands in for a page while it is read: a small spinner with its words, drawn only when the wait is long.
///
/// A wait shorter than ``delay`` shows nothing, so a quick read does not flash. The spinner fades in, and appears
/// without a fade with Reduce Motion on.
public struct LoadingSpinner: View {
    /// How long a read goes on before the spinner shows, in seconds.
    public static let delay: Double = 0.3

    private let words: Text?
    private let onShow: (@MainActor () -> Void)?
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - words: What is being read, such as "Reading". It is drawn under the spinner in the secondary color.
    ///   - onShow: Called when the wait has gone past ``delay`` and the spinner shows, so what replaces it can fade in.
    public init(_ words: Text? = nil, onShow: (@MainActor () -> Void)? = nil) {
        self.words = words
        self.onShow = onShow
    }

    public var body: some View {
        ZStack {
            if isShown {
                VStack(spacing: Spacing.step8) {
                    ProgressView().controlSize(.small)
                    if let words {
                        words.textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await wait() }
    }

    /// Shows the spinner once ``delay`` has passed, unless the view goes first.
    private func wait() async {
        guard await Self.waitsOut(Self.delay) else { return }
        onShow?()
        withAnimation(Motion.animation(reduceMotion: reduceMotion)) { isShown = true }
    }

    /// Waits `seconds`, and answers whether the whole wait passed: `false` where the task was cancelled first.
    static func waitsOut(_ seconds: Double) async -> Bool {
        do {
            try await Task.sleep(for: .seconds(seconds))
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}
