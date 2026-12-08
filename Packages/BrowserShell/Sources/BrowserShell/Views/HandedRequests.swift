import BrowserCore
import SwiftUI

extension View {
    /// Takes what the app hands to a browser window from outside it: the palette that Search Items asks for, and a
    /// problem met in the panel over another app.
    ///
    /// Every browser window shares one navigation hub, so only the window with the keyboard takes them, which is the one
    /// the app brought forward. A request waits in the hub until a browser window has the keyboard.
    func takesHandedRequests(model: ShellModel) -> some View {
        modifier(HandedRequests(model: model))
    }
}

private struct HandedRequests: ViewModifier {
    let model: ShellModel
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        content
            .onChange(of: model.navigation.paletteRequest) { take() }
            .onChange(of: model.navigation.problemRequest) { take() }
            .onChange(of: appearsActive, initial: true) { take() }
    }

    private func take() {
        guard appearsActive else { return }
        model.takeHandedRequests()
    }
}
