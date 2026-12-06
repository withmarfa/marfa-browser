import BrowserCore
import BrowserDesign
import SwiftUI

/// The browser's window: the sidebar, the lists and the item structure.
///
/// The app shows one of these for each window and passes it the services it composed and the backend that changes
/// items. The shell draws what it is given and depends on no other package of the app.
public struct BrowserShellView: View {
    @State private var model: ShellModel
    private let homeAttention: @MainActor () -> AnyView

    /// - Parameters:
    ///   - homeAttention: What Home shows above its lists for what needs the owner's attention, which another package
    ///     makes. It shows nothing by default.
    public init(
        services: BrowserServices, backend: any ShellBackend,
        homeAttention: @escaping @MainActor () -> AnyView = { AnyView(EmptyView()) }
    ) {
        _model = State(initialValue: ShellModel(services: services, backend: backend))
        self.homeAttention = homeAttention
    }

    public var body: some View {
        ShellWindow(model: model, homeAttention: homeAttention)
    }
}

/// What the shell offers beyond the foundation.
public enum BrowserShell {}

/// The design system's shared words, which the shell's own `Words` would otherwise hide.
typealias DesignWords = BrowserDesign.Words
