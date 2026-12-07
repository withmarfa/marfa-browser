import SwiftUI

/// What stands in for a page while it is read: a small spinner with its words, drawn only when the wait is long.
///
/// A wait shorter than ``delay`` shows nothing, so a quick read does not flash. The spinner fades in, and appears
/// without a fade with Reduce Motion on.
public struct LoadingSpinner: View {
    /// How long a read goes on before the spinner shows, in seconds.
    public static let delay: Double = 0.3

    private let words: Text?
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter words: What is being read, such as "Reading". It is drawn under the spinner in the secondary color.
    public init(_ words: Text? = nil) {
        self.words = words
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
        .task {
            try? await Task.sleep(for: .seconds(Self.delay))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .default) { isShown = true }
        }
    }
}
