import BrowserCore
import Foundation
import Marfa

/// What the data layer gives the rest of the app for one open Marfa: its listings and its documents.
///
/// The app makes one when a connection opens and passes the two sources to the shell and the editor through
/// `BrowserServices`. Nothing outside this package reaches a working copy directly.
@MainActor
public final class MarfaData: ItemListingSource {
    public let copy: WorkingCopy
    public let documents: MarfaDocuments

    public init(copy: WorkingCopy) {
        self.copy = copy
        documents = MarfaDocuments(copy: copy)
    }

    public func listing(for query: ItemQuery) -> any ItemListing {
        LiveListing(copy: copy, query: query)
    }
}

/// The documents of one working copy.
///
/// Reading and saving are not built yet. A save throws, never succeeds without keeping the text, so a caller that
/// holds text keeps holding it.
public struct MarfaDocuments: ItemDocumentSource {
    let copy: WorkingCopy

    public func document(for id: String) -> any ItemDocument {
        UnbuiltDocument(id: id)
    }
}

/// A save was asked of a document the data layer has not built yet.
public struct DocumentNotBuilt: Error, Hashable, Sendable, CustomStringConvertible {
    public var description: String { "Saving is not available yet, so the text was not saved." }
}

struct UnbuiltDocument: ItemDocument {
    let id: String

    func read() async throws -> ItemSnapshot? { nil }

    func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        throw DocumentNotBuilt()
    }

    func updates() -> AsyncStream<ItemSnapshot> { AsyncStream { $0.finish() } }

    func settlements() -> AsyncStream<SaveSettlement> { AsyncStream { $0.finish() } }
}
