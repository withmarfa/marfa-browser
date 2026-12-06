import Foundation
import Marfa
import MarfaTesting
import Synchronization
import Testing

/// What the editor relies on when it sends text typed while an earlier save of the same item waits in the queue.
///
/// Both edits are read on the version the copy holds, as the editor sends them, and the core moves the later one onto
/// the version the earlier one makes once the earlier is accepted (`queue-and-verdicts/edit-on-answer`). So the later
/// edit can go to the queue at once, and is not taken for another writer's.
struct QueuedEditsTests {
    private static let note = ItemType(
        id: "core.note", label: "Note",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.note"),
            TypeField(name: "body", type: "string", declaredBy: "core.note"),
        ], titleField: "title", bodyField: "body")

    @Test func anEditQueuedBehindAnUnansweredEditOfTheSameTextMovesOntoTheVersionTheFirstMakes() async throws {
        let item = Item(
            id: "item-1", type: "core.note", properties: ["title": .string("Plan"), "body": .string("Old")],
            state: .active, tier: .library, version: 1, schemaVersion: 1, source: "marfa", sourceId: nil,
            occurredAt: "2026-01-02T03:04:05Z", createdAt: "2026-01-02T03:04:05Z", updatedAt: "2026-01-03T03:04:05Z",
            tags: [], title: "Plan", body: "Old", unreadableProperties: nil)
        let fake = WorkingCopy.fake(items: [item], itemTypes: [Self.note])
        let answering = Mutex(false)
        fake.verdict = { _ in answering.withLock { $0 } ? .accepted : nil }
        let copy = fake.copy

        let first = try await copy.items.updateAsRead(
            "item-1", Edit(properties: ["body": .string("First")], baseVersion: 1))
        let second = try await copy.items.updateAsRead(
            "item-1", Edit(properties: ["body": .string("Second")], baseVersion: 1))
        _ = try? await copy.queue.drain()
        #expect(try await copy.items.get("item-1")?.body == "Second", "The copy shows both edits at once.")

        answering.withLock { $0 = true }
        let report = try await copy.queue.drain()

        #expect(report.verdicts.map(\.verdict) == [.accepted, .accepted], "Neither edit became a conflicted copy.")
        let entries = try await copy.queue.all()
        let sentFirst = try #require(entries.first { $0.id == first.id })
        let sentSecond = try #require(entries.first { $0.id == second.id })
        #expect(sentFirst.body["version"]?.integer == 1)
        #expect(sentSecond.body["version"]?.integer == 2, "The second edit went on the version the first made.")
        let held = try #require(try await copy.items.get("item-1"))
        #expect(held.version == 3)
        #expect(held.body == "Second")
        await copy.close()
    }
}
