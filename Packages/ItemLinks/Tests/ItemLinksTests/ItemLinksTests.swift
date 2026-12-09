import BrowserCore
import Foundation
import Marfa
import Testing

@testable import ItemLinks

let instanceID = "0193a1b2-c3d4-7e5f-8a6b-7c8d9e0f1a2b"
let itemID = "019350a4-1b2c-7d3e-8f4a-5b6c7d8e9f01"
let address = URL(string: "https://marfa.example.com")!

/// A context the test moves from state to state.
@MainActor
final class FakeContext: ItemLinkContext {
    var standing: LinkStanding
    var items: [String: LinkedItem] = [:]
    private(set) var asked: [String] = []

    init(standing: LinkStanding) {
        self.standing = standing
    }

    func holding(_ itemID: String) async -> LinkedItem {
        asked.append(itemID)
        return items[itemID] ?? .notHeld
    }
}

@MainActor
func makeRouter(
    _ context: FakeContext?, patience: Duration = .milliseconds(300), hub: NavigationHub = NavigationHub()
) -> (router: ItemLinkRouter, hub: NavigationHub) {
    let defaults = UserDefaults(suiteName: UUID().uuidString) ?? .standard
    let router = ItemLinkRouter(
        navigation: hub, workspace: FakeWorkspace(), defaults: defaults, patience: patience, interval: .milliseconds(5))
    router.context = context
    return (router, hub)
}

/// Waits for the router's routing, which the tests never see directly, to make `until` true.
///
/// It gives up after 400 tries without failing, so the expectation that follows is what fails.
@MainActor
func settle(_ until: @MainActor () -> Bool) async {
    for _ in 0..<400 where !until() { try? await Task.sleep(for: .milliseconds(5)) }
}

let appLink = URL(string: "marfa://\(instanceID)/\(itemID)")!

@MainActor
struct ItemLinkRouterTests {
    @Test func aLinkToAnItemOpensItWithThePersonsOwnChoice() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = makeRouter(context)
        #expect(router.handle(appLink))
        await settle { hub.openRequest != nil }
        #expect(hub.openRequest == NavigationHub.OpenRequest(itemID: itemID, opening: nil))
        #expect(router.refusal == nil)
    }

    @Test func anArchivedItemOpensToo() async {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.archived)
        let (router, hub) = makeRouter(context)
        router.handle(appLink)
        await settle { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func theWebFormOpensTheItemInTheMarfaAtThatAddress() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = makeRouter(context)
        #expect(router.handle(try #require(URL(string: "https://marfa.example.com/i/\(itemID)"))))
        await settle { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aWebLinkToAnotherAddressIsToAnotherMarfa() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = makeRouter(context)
        router.handle(try #require(URL(string: "https://other.example.com/i/\(itemID)")))
        await settle { router.refusal != nil }
        #expect(router.refusal == .otherMarfa)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkToAnotherMarfaIsRefusedWithoutAskingTheCopy() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        let (router, hub) = makeRouter(context)
        let other = try #require(URL(string: "marfa://0193a1b2-c3d4-7e5f-8a6b-000000000000/\(itemID)"))
        router.handle(other)
        await settle { router.refusal != nil }
        #expect(router.refusal == .otherMarfa)
        #expect(context.asked.isEmpty)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkWhenNotSignedInIsRefused() async {
        let (router, hub) = makeRouter(FakeContext(standing: .notSignedIn))
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .notSignedIn)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkWithNoConnectionAtAllIsRefusedAsNotSignedIn() async {
        let (router, _) = makeRouter(nil)
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .notSignedIn)
    }

    @Test func aCopyThatFailedToOpenIsRefused() async {
        let (router, _) = makeRouter(FakeContext(standing: .failed))
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .couldNotOpen)
    }

    @Test func anItemTheCopyDoesNotHoldIsNotFound() async {
        let (router, hub) = makeRouter(FakeContext(standing: .open(instanceID: instanceID, address: address)))
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .notFound)
        #expect(hub.openRequest == nil)
    }

    @Test func anItemInTheBinIsRefusedAndNotOpened() async {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.trashed)
        let (router, hub) = makeRouter(context)
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .inBin)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkArrivingWhileTheCopyOpensWaitsAndThenOpens() async {
        let context = FakeContext(standing: .opening)
        context.items[itemID] = .held(.active)
        let (router, hub) = makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(hub.openRequest == nil)
        #expect(router.refusal == nil)
        context.standing = .open(instanceID: instanceID, address: address)
        await settle { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aLinkWaitsWhileTheCopyFillsAndThenFindsTheItem() async {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .stillFilling
        let (router, hub) = makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(hub.openRequest == nil)
        context.items[itemID] = .held(.active)
        await settle { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aLinkWaitsWhileTheCopyOpensThenRefusesWhenItNeverDoes() async {
        let (router, hub) = makeRouter(FakeContext(standing: .opening), patience: .milliseconds(60))
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .stillOpening)
        #expect(hub.openRequest == nil)
    }

    @Test func aLinkWhileTheCopyFillsAndNeverFinishesIsRefusedAsStillOpening() async {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .stillFilling
        let (router, _) = makeRouter(context, patience: .milliseconds(60))
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .stillOpening)
    }

    @Test func aNewerLinkReplacesOneThatIsWaiting() async throws {
        let context = FakeContext(standing: .opening)
        let second = "019350a4-1b2c-7d3e-8f4a-5b6c7d8e9f02"
        context.items[itemID] = .held(.active)
        context.items[second] = .held(.active)
        let (router, hub) = makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        try? await Task.sleep(for: .milliseconds(20))
        router.handle(try #require(URL(string: "marfa://\(instanceID)/\(second)")))
        context.standing = .open(instanceID: instanceID, address: address)
        await settle { hub.openRequest != nil }
        try? await Task.sleep(for: .milliseconds(40))
        #expect(hub.openRequest?.itemID == second)
        #expect(context.asked == [second])
    }

    @Test func aNewLinkClearsTheRefusalOfTheLastOne() async {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        let (router, hub) = makeRouter(context)
        router.handle(appLink)
        await settle { router.refusal != nil }
        context.items[itemID] = .held(.active)
        router.handle(appLink)
        #expect(router.refusal == nil)
        await settle { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aMalformedLinkIsLeftAloneWithoutARefusal() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        let (router, hub) = makeRouter(context)
        let bad = [
            "marfa://\(instanceID)/not-an-item", "marfa://\(instanceID)/\(itemID)/",
            "marfa://\(instanceID)/\(itemID)?x=1", "marfa://", "https://example.com",
            "com.withmarfa.browser://callback?code=1",
        ]
        for text in bad {
            #expect(!router.handle(try #require(URL(string: text))), "\(text)")
        }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(router.refusal == nil)
        #expect(hub.openRequest == nil)
        #expect(context.asked.isEmpty)
    }

    @Test func theSchemeIgnoresCase() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = makeRouter(context)
        #expect(router.handle(try #require(URL(string: "MARFA://\(instanceID)/\(itemID)"))))
        await settle { hub.openRequest != nil }
        #expect(hub.openRequest?.itemID == itemID)
    }

    @Test func aLinkNeverWritesToTheNavigationButTheOpenRequest() async {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .held(.active)
        let (router, hub) = makeRouter(context)
        router.handle(appLink)
        await settle { hub.openRequest != nil }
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
