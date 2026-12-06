import SwiftUI

extension View {
    /// Shows why a link opened nothing, and the first-launch offer to open Marfa links in this app.
    ///
    /// Put it on the browser window's content, which the router's alerts come in front of.
    public func itemLinkAlerts(_ router: ItemLinkRouter) -> some View {
        modifier(ItemLinkAlerts(router: router))
    }
}

private struct ItemLinkAlerts: ViewModifier {
    let router: ItemLinkRouter

    private enum Notice: Identifiable {
        case refusal(ItemLinkRefusal)
        case offer(DefaultLinkOffer.Pending)

        var id: String {
            switch self {
            case .refusal(let reason): "refusal.\(reason)"
            case .offer: "offer"
            }
        }
    }

    private var notice: Notice? {
        if let refusal = router.refusal { return .refusal(refusal) }
        return router.defaultOffer.pending.map(Notice.offer)
    }

    func body(content: Content) -> some View {
        // Every button clears what it showed, so the alert needs no other way to dismiss itself.
        content.alert(
            title, isPresented: Binding(get: { notice != nil }, set: { _ in }), presenting: notice
        ) { notice in
            switch notice {
            case .refusal:
                Button(Words.ok) { router.dismissRefusal() }
            case .offer:
                Button(Words.makeDefault) { Task { await router.defaultOffer.accept() } }
                Button(Words.notNow, role: .cancel) { router.defaultOffer.decline() }
            }
        } message: { notice in
            switch notice {
            case .refusal(let reason): Text(verbatim: reason.message)
            case .offer(let pending): Text(verbatim: Words.makeDefaultMessage(otherApp: pending.otherApp))
            }
        }
    }

    private var title: String {
        switch notice {
        case .refusal(let reason)?: reason.title
        case .offer?: Words.makeDefaultTitle
        case nil: ""
        }
    }
}
