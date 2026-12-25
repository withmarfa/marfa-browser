import AuthenticationServices
import BrowserCore
import Observation
import SwiftUI
import TestSupport

/// This Mac's connector host as a test sets it: how it stands, what it needs of each plugin, and what an install makes.
@MainActor @Observable
final class FakeThisMacHost: ThisMacConnectorHost {
    var state: ThisMacHostState
    /// What each plugin needs of the host, by the host its connector runs on (`nil` for none).
    var needs: [String?: ThisMacNeed] = [:]
    /// What an install does before it ends, such as add the host to the Marfa's list: it answers the host's ID, or
    /// `nil` for an install that fails.
    @ObservationIgnored var install: @MainActor () async -> String? = { nil }
    /// Holds every install until the test opens it.
    @ObservationIgnored let installing = Gate()
    private(set) var installs = 0
    private(set) var reads = 0

    init(_ state: ThisMacHostState = .canInstall) {
        self.state = state
    }

    func need(of plugin: ThisMacPlugin) -> ThisMacNeed? { needs[plugin.host] }

    func read() async { reads += 1 }

    func link(confirmingWith session: WebAuthenticationSession?) async -> String? {
        if case .linked(let id) = state { return id }
        guard state == .canInstall || state.failure?.canTryAgain == true else { return nil }
        installs += 1
        state = .installing
        await installing.wait()
        let id = await install()
        state = id.map { .linked($0) } ?? .installFailed
        return id
    }

    func showLog() {}
}

extension ThisMacHostState {
    /// An install that failed with a log, which Try Again installs again.
    static let installFailed = ThisMacHostState.failed(ThisMacHostFailure(hasLog: true, canTryAgain: true))
}
