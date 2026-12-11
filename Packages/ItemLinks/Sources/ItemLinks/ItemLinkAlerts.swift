import SwiftUI

extension View {
    /// Shows why a link opened nothing, and the first-launch offer to open Marfa links in this app.
    ///
    /// Put it on the browser window's content, which the router's alerts come in front of.
    public func itemLinkAlerts(_ router: ItemLinkRouter) -> some View {
        modifier(ItemLinkAlerts(router: router))
    }
}

/// Two alerts, one for each notice, so that each clears only its own when the system takes it away.
///
/// The offer waits for a refusal to be read.
private struct ItemLinkAlerts: ViewModifier {
    let router: ItemLinkRouter

    func body(content: Content) -> some View {
        content
            .alert(
                router.refusal?.title ?? "",
                isPresented: Binding(get: { router.showsRefusal }, set: { router.showsRefusal = $0 }),
                presenting: router.refusal
            ) { _ in
                Button(Words.ok.string) { router.dismissRefusal() }
            } message: { reason in
                Text(verbatim: reason.message)
            }
            .alert(
                Words.makeDefaultTitle.string,
                isPresented: Binding(get: { router.showsOffer }, set: { router.showsOffer = $0 }),
                presenting: router.defaultOffer.pending
            ) { _ in
                Button(Words.makeDefault.string) { Task { await router.defaultOffer.accept() } }
                Button(Words.notNow.string, role: .cancel) { router.defaultOffer.decline() }
            } message: { pending in
                Text(verbatim: Words.makeDefaultMessage(otherApp: pending.otherApp))
            }
            // A quit ends the offer as Not Now does, rather than being refused without a word.
            .dialogPreventsAppTermination(false)
    }
}
