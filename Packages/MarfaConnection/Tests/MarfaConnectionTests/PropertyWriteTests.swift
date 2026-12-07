import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

@MainActor
struct PropertyWriteTests {
    private func rig(version: Int64 = 3) throws -> Rig {
        var item = ShellFixtures.item("a", title: "Plan", body: "# Heading\ntext\n", version: version)
        item.properties["place"] = .string("Lisbon")
        item.properties["status"] = .string("open")
        return try Rig(items: [item])
    }

    @Test func aPropertyIsWrittenAtTheVersionReadAndNothingElseChanges() async throws {
        let rig = try rig()
        let answer = await rig.backend.setProperty("place", to: .string("Porto"), of: "a", readAt: 3)
        #expect(answer == .saved)
        let now = try #require(try await rig.fake.copy.items.get("a"))
        #expect(now.properties["place"] == .string("Porto"))
        #expect(now.properties["status"] == .string("open"))
        #expect(now.properties["title"] == .string("Plan"))
        #expect(now.properties["body"] == .string("# Heading\ntext\n"))
        #expect(rig.keeper.writes == 1)
    }

    @Test func aPropertyWrittenWhileTheCopyTakesANewSignInIsWrittenOnceItHasIt() async throws {
        let rig = try rig()
        rig.keeper.changeKey(forWrites: 3)
        let answer = await rig.backend.setProperty("place", to: .string("Porto"), of: "a", readAt: 3)
        #expect(answer == .saved, "A write the copy did not make was refused.")
        #expect(rig.keeper.writes == 1)
        let now = try #require(try await rig.fake.copy.items.get("a"))
        #expect(now.properties["place"] == .string("Porto"))
    }

    @Test func aClearTakesTheOnePropertyOut() async throws {
        let rig = try rig()
        #expect(await rig.backend.setProperty("place", to: nil, of: "a", readAt: 3) == .saved)
        let now = try #require(try await rig.fake.copy.items.get("a"))
        #expect(now.properties["place"] == nil)
        #expect(now.properties["status"] == .string("open"))
    }

    @Test func aNewerVersionIsNotWrittenOverAndSaysWhatItHoldsNow() async throws {
        let rig = try rig(version: 5)
        let answer = await rig.backend.setProperty("place", to: .string("Porto"), of: "a", readAt: 3)
        #expect(answer == .newer(value: .string("Lisbon"), version: 5))
        let now = try #require(try await rig.fake.copy.items.get("a"))
        #expect(now.properties["place"] == .string("Lisbon"))
    }

    @Test func theNewerVersionCanBeWrittenAtOnceItIsKnown() async throws {
        let rig = try rig(version: 5)
        #expect(await rig.backend.setProperty("place", to: .string("Porto"), of: "a", readAt: 5) == .saved)
    }

    @Test func aPropertyOfAnItemTheCopyLostIsRefused() async throws {
        let rig = try rig()
        let answer = await rig.backend.setProperty("place", to: .string("Porto"), of: "gone", readAt: 1)
        guard case .refused = answer else {
            Issue.record("Expected a refusal, got \(answer)")
            return
        }
    }

    @Test func theDetailSaysWhichVersionItWasReadAt() async throws {
        let detail = try #require(await rig(version: 7).backend.detail(of: "a", properties: ["place"]))
        #expect(detail.version == 7)
    }

    @Test func aTypeCarriesTheFieldsThePanelCanChange() async throws {
        let note = try #require(await rig().backend.types().first { $0.id == "core.note" })
        #expect(note.fields.map(\.name) == ["title", "body"])
        #expect(note.fields.allSatisfy { $0.kind == .text })
    }
}
