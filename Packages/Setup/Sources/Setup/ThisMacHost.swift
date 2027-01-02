import AppKit
import AuthenticationServices
import BrowserCore
import Foundation
import MarfaInstall
import Observation
import SwiftUI

/// The connector host on this Mac for one open Marfa, as a plugin's page shows it and runs a connector on it.
///
/// It reads and acts through the app's one `LocalPrograms`, so This Mac and every plugin page show the same host and the
/// same install, and an install started from a page carries on when the page goes.
@MainActor @Observable
public final class ThisMacHost: ThisMacConnectorHost {
    @ObservationIgnored private let programs: LocalPrograms
    @ObservationIgnored private let currentControl: @MainActor () -> any MarfaControl
    @ObservationIgnored private let hostName: String
    @ObservationIgnored private let appName: String

    /// - Parameters:
    ///   - programs: The app's programs on this Mac.
    ///   - control: The open Marfa with its current sign-in, which makes the host an install links.
    ///   - hostName: The name a new host takes in the Marfa: this Mac's.
    ///   - appName: The app's name, as the person sees it.
    public init(
        programs: LocalPrograms, control: @escaping @MainActor () -> any MarfaControl, hostName: String,
        appName: String
    ) {
        self.programs = programs
        self.currentControl = control
        self.hostName = hostName
        self.appName = appName
    }

    private var control: any MarfaControl { currentControl() }

    /// A host the open Marfa still lists from an install that did not finish is that install as it ended, never one
    /// to install again beside it.
    public var state: ThisMacHostState {
        let address = control.address
        return Self.state(of: programs.shownHost(open: address), canInstall: programs.canInstallHost, open: address)
    }

    /// A host that can't be read, or may be linked to another Marfa after an install that did not finish, is not
    /// known yet, so a plugin's page never takes it to be free of another Marfa.
    static func state(of host: HostState, canInstall: Bool, open address: URL) -> ThisMacHostState {
        let needsYou = ThisMacHostState.unavailable(Words.pluginHostNeedsYou.string)
        switch host {
        case .unknown, .unreadable, .removing(nil): return .unknown
        case .notInstalled: return canInstall ? .canInstall : .unavailable(Words.hostNotThisBuild.string)
        case .installing: return .installing
        case .failed: return .failed(ThisMacHostFailure(hasLog: true, canTryAgain: true))
        case .proofUnavailable, .unconfirmed: return .failed(ThisMacHostFailure(hasLog: false, canTryAgain: true))
        case .proofFailed, .proofOutdated: return .failed(ThisMacHostFailure(hasLog: true, canTryAgain: false))
        case .installed(let status), .updating(let status, _):
            return notLinkedHere(status, open: address) ?? status.id.map { .linked($0) } ?? needsYou
        case .removing(let status?): return notLinkedHere(status, open: address) ?? needsYou
        case .stillListed(let listed) where SameMarfa.matches(listed.origin, address): return .canInstall
        case .mayBeListed(let listed) where !SameMarfa.matches(listed.origin, address): return .unknown
        case .stillListed, .unlisting, .mayBeListed: return needsYou
        }
    }

    /// How a host read as `status` stands when it is not linked to the Marfa at `address`, or `nil` when it is.
    private static func notLinkedHere(_ status: ConnectorHostStatus, open address: URL) -> ThisMacHostState? {
        guard status.linked, let origin = status.origin else { return .unavailable(Words.pluginHostNeedsYou.string) }
        return SameMarfa.matches(origin, address) ? nil : .linkedToAnother(ThisMacRows.shown(origin))
    }

    public func need(of plugin: ThisMacPlugin) -> ThisMacNeed? {
        guard let host = plugin.host else {
            let words: String? =
                switch (programs.shownHost(open: control.address), programs.hostProblem) {
                case _ where programs.changedSinceShown: Words.thisMacChanged.string
                case (.failed, .notForgotten(let reason)): Words.pluginHostNotForgotten(reason)
                case (.failed, _): Words.pluginHostFailed.string
                case (.proofUnavailable, _): Words.pluginHostProofUnavailable.string
                case (.proofFailed, _): Words.pluginHostProofFailed(appName)
                case (.proofOutdated, _): Words.pluginHostProofOutdated(appName)
                case (.unconfirmed(let why), _): Words.pluginHostUnconfirmed(why).string
                default: nil
                }
            return words.map { ThisMacNeed(.whereItRuns, words: $0) }
        }
        guard case .installed(let status) = programs.connectorHost, state == .linked(host), status.isStopped,
            !programs.isStartingHost
        else { return nil }
        return ThisMacNeed(.onThisMac, words: Words.pluginHostNotRunning.string)
    }

    public func read() async {
        await programs.readHost(open: control.address)
    }

    public func link(confirmingWith session: WebAuthenticationSession?) async -> String? {
        programs.changedSinceShown = false
        if let job = programs.jobs[.host], job.work == .installingHost {
            await job.task.value
        } else {
            if state == .unknown { await read() }
            if state == .canInstall || state.failure?.canTryAgain == true {
                await programs.installHost(on: control, named: hostName, confirmingWith: session)
            }
        }
        // A host that appeared since the page was read is shown, and nothing is put on it unasked.
        guard !programs.changedSinceShown, case .linked(let id) = state else { return nil }
        return id
    }

    public func showLog() {
        guard let failure = programs.hostLog(open: control.address), let file = HostLog.write(failure) else { return }
        NSWorkspace.shared.open(file)
    }
}
