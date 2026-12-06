import BrowserCore
import Foundation
import Testing

@testable import ItemLinks

@MainActor
struct LinkNoticeTests {
    /// A router with a refusal showing and an offer waiting behind it.
    private func routerWithBoth() async -> ItemLinkRouter {
        let workspace = FakeWorkspace()
        workspace.current = URL(filePath: "/Applications/Marfa.app")
        let defaults = UserDefaults(suiteName: UUID().uuidString) ?? .standard
        let router = ItemLinkRouter(
            navigation: .init(), workspace: workspace, defaults: defaults, patience: .milliseconds(20),
            interval: .milliseconds(5))
        router.defaultOffer.offerOnFirstLaunch()
        router.handle(appLink)
        await settle { router.refusal != nil }
        return router
    }

    @Test func aRefusalDismissedByTheSystemIsCleared() async {
        let router = await routerWithBoth()
        #expect(router.showsRefusal)
        router.showsRefusal = false
        #expect(router.refusal == nil)
        #expect(!router.showsRefusal)
    }

    @Test func theOfferWaitsBehindARefusalAndIsNotAnsweredByDismissingIt() async {
        let router = await routerWithBoth()
        #expect(!router.showsOffer)
        router.showsRefusal = false
        #expect(router.showsOffer)
        #expect(router.defaultOffer.pending != nil)
    }

    @Test func anOfferDismissedWithoutAButtonCountsAsNotNow() async {
        let router = await routerWithBoth()
        router.dismissRefusal()
        #expect(router.showsOffer)
        router.showsOffer = false
        #expect(router.defaultOffer.pending == nil)
        #expect(!router.showsOffer)
    }

    @Test func aRefusalAnswersWithNoOfferShowsNothingToDismiss() {
        let (router, _) = makeRouter(nil)
        #expect(!router.showsRefusal)
        #expect(!router.showsOffer)
        router.showsRefusal = false
        router.showsOffer = false
        #expect(router.refusal == nil)
    }
}

@MainActor
struct LinkReadFailureTests {
    @Test func aCopyThatCannotBeReadIsRefusedWithWhatFailedAndWithoutWaiting() async {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .unreadable(reason: "The disk is full.")
        let (router, hub) = makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        await settle { router.refusal != nil }
        #expect(router.refusal == .couldNotRead(reason: "The disk is full."))
        #expect(router.refusal?.message.contains("The disk is full.") == true)
        #expect(router.refusal?.message != ItemLinkRefusal.stillOpening.message)
        #expect(hub.openRequest == nil)
        #expect(context.asked.count == 1)
    }
}
