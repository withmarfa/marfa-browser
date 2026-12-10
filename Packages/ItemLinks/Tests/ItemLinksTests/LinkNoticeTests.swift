import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemLinks

@MainActor
struct LinkNoticeTests {
    /// A router with a refusal showing and an offer waiting behind it.
    private func routerWithBoth() async throws -> ItemLinkRouter {
        let workspace = FakeWorkspace()
        workspace.current = URL(filePath: "/Applications/Marfa.app")
        let defaults = try ScratchDefaults.make()
        let router = ItemLinkRouter(
            navigation: .init(), workspace: workspace, defaults: defaults, patience: .milliseconds(20),
            interval: .milliseconds(5))
        router.defaultOffer.offerOnFirstLaunch()
        router.handle(appLink)
        try await reach { router.refusal != nil }
        return router
    }

    @Test func aRefusalDismissedByTheSystemIsCleared() async throws {
        let router = try await routerWithBoth()
        #expect(router.showsRefusal)
        router.showsRefusal = false
        #expect(router.refusal == nil)
        #expect(!router.showsRefusal)
    }

    @Test func theOfferWaitsBehindARefusalAndIsNotAnsweredByDismissingIt() async throws {
        let router = try await routerWithBoth()
        #expect(!router.showsOffer)
        router.showsRefusal = false
        #expect(router.showsOffer)
        #expect(router.defaultOffer.pending != nil)
    }

    @Test func anOfferDismissedWithoutAButtonCountsAsNotNow() async throws {
        let router = try await routerWithBoth()
        router.dismissRefusal()
        #expect(router.showsOffer)
        router.showsOffer = false
        #expect(router.defaultOffer.pending == nil)
        #expect(!router.showsOffer)
    }

    @Test func aRefusalAnswersWithNoOfferShowsNothingToDismiss() throws {
        let (router, _) = try makeRouter(nil)
        #expect(!router.showsRefusal)
        #expect(!router.showsOffer)
        router.showsRefusal = false
        router.showsOffer = false
        #expect(router.refusal == nil)
    }
}

@MainActor
struct LinkReadFailureTests {
    @Test func aCopyThatCannotBeReadIsRefusedWithWhatFailedAndWithoutWaiting() async throws {
        let context = FakeContext(standing: .open(instanceID: instanceID, address: address))
        context.items[itemID] = .unreadable(reason: "The disk is full.")
        let (router, hub) = try makeRouter(context, patience: .seconds(5))
        router.handle(appLink)
        try await reach { router.refusal != nil }
        #expect(router.refusal == .couldNotRead(reason: "The disk is full."))
        #expect(router.refusal?.message.contains("The disk is full.") == true)
        #expect(router.refusal?.message != ItemLinkRefusal.stillOpening.message)
        #expect(hub.openRequest == nil)
        #expect(context.asked.count == 1)
    }
}
