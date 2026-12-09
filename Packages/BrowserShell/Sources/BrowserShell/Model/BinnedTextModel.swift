import BrowserCore
import Marfa
import Observation

/// The text of an item that was opened in the Bin, read to be shown and never changed.
///
/// The text comes from the properties the item's own type names for its text, as the copy holds them, so it is the
/// item's bytes as they are.
@MainActor
@Observable
final class BinnedTextModel {
    enum State: Equatable {
        case reading
        /// The item's text, or `nil` for an item that has none.
        case text(String?)
        /// The copy does not hold the item, which only the Marfa's own Bin lists.
        case notHere
        case unreadable
    }

    private(set) var state = State.reading

    /// Reads the text of the item `itemID` of `type`, and keeps the last answer while it reads again.
    func read(_ itemID: String, type: String, forms: any ItemMaking, reader: any ItemReading) async {
        let answer: State
        do {
            let bodyField = try await forms.form(for: type).bodyField
            if let detail = try await reader.detail(of: itemID, properties: bodyField.map { [$0] } ?? []) {
                answer = .text(bodyField.flatMap { detail.properties[$0]?.string })
            } else {
                answer = .notHere
            }
        } catch {
            answer = .unreadable
        }
        if !Task.isCancelled { state = answer }
    }
}
