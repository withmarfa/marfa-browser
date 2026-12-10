import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import ItemLinks

let instanceID = "0193a1b2-c3d4-7e5f-8a6b-7c8d9e0f1a2b"
let itemID = "019350a4-1b2c-7d3e-8f4a-5b6c7d8e9f01"
let address = URL(string: "https://marfa.example.com")!

/// A context the test moves from state to state.
@MainActor
final class FakeContext: ItemLinkContext {
    var items: [String: LinkedItem] = [:]
    private(set) var asked: [String] = []
    /// How many times the router has looked at where the copy stands, which a waiting link does on each try.
    private(set) var standingLooks = 0
    private var held: LinkStanding

    var standing: LinkStanding {
        get {
            standingLooks += 1
            return held
        }
        set { held = newValue }
    }

    init(standing: LinkStanding) {
        held = standing
    }

    func holding(_ itemID: String) async -> LinkedItem {
        asked.append(itemID)
        return items[itemID] ?? .notHeld
    }
}

@MainActor
func makeRouter(
    _ context: FakeContext?, patience: Duration = .milliseconds(300), hub: NavigationHub = NavigationHub()
) throws -> (router: ItemLinkRouter, hub: NavigationHub) {
    let defaults = try ScratchDefaults.make("ItemLinks")
    let router = ItemLinkRouter(
        navigation: hub, workspace: FakeWorkspace(), defaults: defaults, patience: patience, interval: .milliseconds(5))
    router.context = context
    return (router, hub)
}

let appLink = URL(string: "marfa://\(instanceID)/\(itemID)")!

@MainActor
struct ItemLinkRouterTests {
    @Test func aLinkToAnItemOpensItWithThePersonsOwnChoice() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = try makeRouter(context)
        #expect(router.handle(appLink))
        try await reach { hub.openRequest != nil }
        #expect(hub.openRequest == NavigationHub.OpenRequest(itemID: itemID, opening: nil))
        #expect(router.refusal == nil)
    }

    @Test func anArchivedItemOpensToo() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.archived)
        let (router, hub) = try makeRouter(context)
        router.handle(appLink)
        try await reach { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func theWebFormOpensTheItemInTheMarfaAtThatAddress() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = try makeRouter(context)
        #expect(router.handle(try #require(URL(string: "https://marfa.example.com/i/\(itemID)"))))
        try await reach { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aWebLinkToAnotherAddressIsToAnotherMarfa() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = try makeRouter(context)
        router.handle(try #require(URL(string: "https://other.example.com/i/\(itemID)")))
        try await reach { router.refusal != nil }
        #expect(router.refusal == .otherMarfa)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkToAnotherMarfaIsRefusedWithoutAskingTheCopy() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        let (router, hub) = try makeRouter(context)
        let other = try #require(URL(string: "marfa://0193a1b2-c3d4-7e5f-8a6b-000000000000/\(itemID)"))
        router.handle(other)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .otherMarfa)
        #expect(context.asked.isEmpty)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkWhenNotSignedInIsRefused() async throws {
        let (router, hub) = try makeRouter(FakeContext(standing: .notSignedIn))
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .notSignedIn)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkWithNoConnectionAtAllIsRefusedAsNotSignedIn() async throws {
        let (router, _) = try makeRouter(nil)
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .notSignedIn)
    }

    @Test func aCopyThatFailedToOpenIsRefused() async throws {
        let (router, _) = try makeRouter(FakeContext(standing: .failed))
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .couldNotOpen)
    }

    @Test func anItemTheCopyDoesNotHoldIsNotFound() async throws {
        let (router, hub) = try makeRouter(FakeContext(standing: .open(instanceID: instanceID, address: address)))
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .notFound)
        #expect(hub.openRequest == nil)
    }

    @Test func anItemInTheBinIsRefusedAndNotOpened() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.trashed)
        let (router, hub) = try makeRouter(context)
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .inBin)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkArrivingWhileTheCopyOpensWaitsAndThenOpens() async throws {
        let context = FakeContext(standing: .opening)
        context.items[itemID] = .held(.active)
        let (router, hub) = try makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        try await reach { context.standingLooks >= 3 }
        #expect(hub.openRequest == nil)
        #expect(router.refusal == nil)
        context.standing = .open(instanceID: instanceID, address: address)
        try await reach { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aLinkWaitsWhileTheCopyFillsAndThenFindsTheItem() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .stillFilling
        let (router, hub) = try makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        try await reach { context.asked.count >= 3 }
        #expect(hub.openRequest == nil)
        context.items[itemID] = .held(.active)
        try await reach { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aLinkWaitsWhileTheCopyOpensThenRefusesWhenItNeverDoes() async throws {
        let (router, hub) = try makeRouter(FakeContext(standing: .opening), patience: .milliseconds(60))
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .stillOpening)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkWhileTheCopyFillsAndNeverFinishesIsRefusedAsStillOpening() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .stillFilling
        let (router, _) = try makeRouter(context, patience: .milliseconds(60))
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .stillOpening)
    }

    @Test func aNewerLinkReplacesOneThatIsWaiting() async throws {
        let context = FakeContext(standing: .opening)
        let second = "019350a4-1b2c-7d3e-8f4a-5b6c7d8e9f02"
        context.items[itemID] = .held(.active)
        context.items[second] = .held(.active)
        let (router, hub) = try makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        try await reach { context.standingLooks >= 1 }
        router.handle(try #require(URL(string: "marfa://\(instanceID)/\(second)")))
        context.standing = .open(instanceID: instanceID, address: address)
        try await reach { hub.openRequest != nil }
        // The first link, were it still waiting, would find the copy open at its next try, a few milliseconds on.
        try await Task.sleep(for: .milliseconds(40))
        #expect(hub.openRequest?.itemID == second)
        #expect(context.asked == [second])
    }

    @Test func aNewLinkClearsTheRefusalOfTheLastOne() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        let (router, hub) = try makeRouter(context)
        router.handle(appLink)
        try await reach { router.refusal != nil }
        context.items[itemID] = .held(.active)
        router.handle(appLink)
        #expect(router.refusal == nil)
        try await reach { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aMalformedLinkIsLeftAloneWithoutARefusal() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        let (router, hub) = try makeRouter(context)
        let bad = [
            "marfa://\(instanceID)/not-an-item", "marfa://\(instanceID)/\(itemID)/",
            "marfa://\(instanceID)/\(itemID)?x=1", "marfa://", "https://example.com",
            "com.withmarfa.browser://callback?code=1",
        ]
        for text in bad {
            #expect(!router.handle(try #require(URL(string: text))), "\(text)")
        }
        #expect(router.refusal == nil)
        #expect(hub.openRequest == nil)
        #expect(context.asked.isEmpty)
    }

    @Test func theSchemeIgnoresCase() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = try makeRouter(context)
        #expect(router.handle(try #require(URL(string: "MARFA://\(instanceID)/\(itemID)"))))
        try await reach { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aLinkNeverWritesToTheNavigationButTheOpenRequest() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = try makeRouter(context)
        router.handle(appLink)
        try await reach { hub.openRequest != nil }
        #expect(hub.place == .home)
        #expect(!hub.canGoBack)
    }
}

struct ItemLinkOriginTests {
    @Test func theOriginLeavesOutTheSchemesOwnPortAndLowercases() throws {
        let shouting = try #require(URL(string: "https://Marfa.Example.com:443/"))
        #expect(ItemLink.origin(of: shouting) == "https://marfa.example.com")
        #expect(ItemLink.origin(of: try #require(URL(string: "http://localhost:8080"))) == "http://localhost:8080")
        #expect(ItemLink.origin(of: try #require(URL(string: "http://localhost:80"))) == "http://localhost")
        #expect(ItemLink.origin(of: try #require(URL(string: "file:///tmp"))) == nil)
    }
}
