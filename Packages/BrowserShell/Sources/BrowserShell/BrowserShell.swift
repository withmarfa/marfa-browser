import BrowserCore
import SwiftUI

/// The browser's window: its bar, the lists and the item structure.
///
/// The app shows one of these for each window and passes it the open Marfa's model, which every window shares. The
/// shell draws what it is given and depends on no other package of the app.
public struct BrowserShellView: View {
    @State private var model: ShellModel
    private let homeAttention: @MainActor () -> AnyView

    /// - Parameters:
    ///   - marfa: The open Marfa's model, which the app made and every window of the Marfa shares.
    ///   - homeAttention: What Home shows above its lists for what needs the owner's attention, which another package
    ///     makes. It shows nothing by default.
    public init(
        marfa: MarfaModel,
        homeAttention: @escaping @MainActor () -> AnyView = { AnyView(EmptyView()) }
    ) {
        _model = State(initialValue: ShellModel(marfa: marfa))
        self.homeAttention = homeAttention
    }

    public var body: some View {
        ShellWindow(model: model, homeAttention: homeAttention)
    }
}

/// What the shell offers beyond the foundation.
public enum BrowserShell {}
