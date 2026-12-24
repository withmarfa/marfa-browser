import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

/// The Types page's model against a test Marfa, with a real copy that is behind it.
///
/// It runs only when `MARFA_API_URL` and `MARFA_API_KEY` name a test instance and `MARFA_LIVE_DELETES` equals
/// `MARFA_API_URL`. It makes one type and deletes it.
@MainActor
@Suite(.enabled(if: LiveMarfa.allowsWrites), .timeLimit(.minutes(2)))
struct LiveTypesTests {
    @Test func aSavedChangeStaysOnThePageThoughTheCopyIsBehind() async throws {
        let live = try #require(LiveMarfa())
        let server = try Server(url: live.url, key: live.key)
        let client = Client(server)
        let new = NewType(name: "live-types-\(UUID().uuidString.prefix(8).lowercased())", label: "Before")
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        _ = try await client.register(itemType: TypesModel.definition(of: new))
        defer {
            try? FileManager.default.removeItem(at: folder)
            let revision = try? await server.definition(ofItemType: new.id)["revision"]?.string
            try? await client.delete(itemType: new.id, revision: revision)
        }
        let copy = try await WorkingCopy.open(store: folder, server: server)
        _ = try await copy.hydrate(types: [new.id], tier: .all)
        let model = TypesModel(
            context: OwnerContext(server: server, grants: FixedGrants.everything),
            source: MarfaTypes(
                read: { try await copy.catalog.fromServer().itemTypes },
                readHeld: { try await copy.catalog.itemTypes() }))
        await model.reload()

        #expect(await model.change(new.id, [.label("After")]) == nil)

        let copied = try await copy.catalog.itemTypes().first { $0.id == new.id }
        #expect(copied?.label == "Before", "The copy is behind.")
        #expect(model.row(new.id)?.title == "After")
        #expect(await model.change(new.id, [.feedDays(7)]) == nil)
        #expect(await model.setIcon("lucide:leaf", of: new.id) == nil)
        #expect(await model.change(new.id, [.description("A note")]) == nil)
        #expect(model.row(new.id)?.type.feedDays == 7)
        #expect(await model.delete(new.id) == nil)
        #expect(model.row(new.id) == nil)
    }
}
