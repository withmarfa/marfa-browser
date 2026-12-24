import Foundation
import Marfa
import Synchronization

@testable import OwnerPages

/// The types a Marfa holds, as the copy's catalog reads them and as the Marfa lists them.
final class HeldTypes: OwnerTypeSource {
    private let held: Mutex<[ItemType]>

    init(_ types: [ItemType]) { held = Mutex(types) }

    func replace(_ types: [ItemType]) { held.withLock { $0 = types } }

    func itemTypes() async throws -> [ItemType] { held.withLock { $0 } }

    /// What the Marfa answers `GET /types` with, at a revision no page read.
    var listing: ScriptedMarfa.Reply {
        let types = held.withLock { $0 }.map { type -> [String: Any] in
            [
                "id": type.id, "label": type.label ?? "", "plural": type.plural, "description": type.description ?? "",
                "fields": [String: Any](), "own_roles": [String](), "revision": "stale-in-definition",
            ]
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["data": types])) ?? Data()
        return .ok(String(decoding: data, as: UTF8.self))
    }
}
