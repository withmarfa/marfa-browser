import Foundation
import SwiftUI

/// Adds files dropped on a view that takes drops itself, as a drop on its window does.
///
/// The editor's text takes a drop of pictures into the text, and hands any other drop of files to this, which the
/// browser window sets to its Add Files. A window that does not set it refuses those drops.
public struct DroppedFilesAction: Sendable {
    private let action: @MainActor @Sendable ([URL]) -> Bool

    /// - Parameter action: Adds the files and returns whether it took them.
    public init(_ action: @escaping @MainActor @Sendable ([URL]) -> Bool) {
        self.action = action
    }

    /// Adds `files`, and returns whether they were taken.
    @MainActor
    public func callAsFunction(_ files: [URL]) -> Bool {
        action(files)
    }
}

extension EnvironmentValues {
    /// What a drop of files that a view does not take itself does, or `nil` when the window takes none.
    @Entry public var addDroppedFiles: DroppedFilesAction? = nil
}
