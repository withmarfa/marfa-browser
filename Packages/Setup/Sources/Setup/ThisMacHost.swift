import AppKit
import BrowserCore
import Foundation
import MarfaInstall
import Observation

/// The connector host on this Mac for one open Marfa, as a plugin's page shows it and runs a connector on it.
///
/// It reads and acts through the app's one `LocalPrograms`, so This Mac and every plugin page show the same host and the
/// same install, and an install started from a page carries on when the page goes.
@MainActor @Observable
public final class ThisMacHost: ThisMacConnectorHost {
    @ObservationIgnored private let programs: LocalPrograms
    @ObservationIgnored private let currentControl: @MainActor () -> any MarfaControl
    @ObservationIgnored private let hostName: String

    /// - Parameters:
    ///   - programs: The app's programs on this Mac.
    ///   - control: The open Marfa with its current sign-in, which makes the host an install links.
    ///   - hostName: The name a new host takes in the Marfa: this Mac's.
    public init(programs: LocalPrograms, control: @escaping @MainActor () -> any MarfaControl, hostName: String) {
        self.programs = programs
        self.currentControl = control
        self.hostName = hostName
    }

    private var control: any MarfaControl { currentControl() }

    /// A host the open Marfa still lists from an install that did not finish is that install as it ended, never one
    /// to install again beside it.
    public var state: ThisMacHostState {
        let address = control.address
        return Self.state(of: programs.shownHost(open: address), canInstall: programs.canInstallHost, open: address)
    }

    static func state(of host: HostState, canInstall: Bool, open address: URL) -> ThisMacHostState {
        switch host {
        case .unknown: return .unknown
        case .notInstalled: return canInstall ? .canInstall : .unavailable(Words.hostNotThisBuild.string)
        case .installing: return .installing
        case .failed: return .failed
        case .installed(let status), .updating(let status, _):
            guard status.linked, let origin = status.origin else {
                return .unavailable(Words.pluginHostNeedsYou.string)
            }
            guard SameMarfa.matches(origin, address) else {
                return .unavailable(Words.pluginHostLinkedElsewhere(ThisMacRows.shown(origin)))
            }
            return status.id.map { .linked($0) } ?? .unavailable(Words.pluginHostNeedsYou.string)
        case .stillListed(let listed) where SameMarfa.matches(listed.origin, address): return .canInstall
        case .stillListed, .unreadable, .removing, .unlisting, .mayBeListed:
            return .unavailable(Words.pluginHostNeedsYou.string)
        }
    }

    public func need(of plugin: ThisMacPlugin) -> ThisMacNeed? {
        guard let host = plugin.host else {
            return state == .failed ? ThisMacNeed(.whereItRuns, words: Words.pluginHostFailed.string) : nil
        }
        guard case .installed(let status) = programs.connectorHost, state == .linked(host), !status.running,
            status.service?.installed == true
        else { return nil }
        return ThisMacNeed(.onThisMac, words: Words.pluginHostNotRunning.string)
    }

    public func read() async {
        await programs.readHost(open: control.address)
    }

    public func link() async -> String? {
        if let job = programs.jobs[.host], job.work == .installingHost {
            await job.task.value
        } else {
            if state == .unknown { await read() }
            switch state {
            case .canInstall, .failed: await programs.installHost(on: control, named: hostName)
            default: break
            }
        }
        guard case .linked(let id) = state else { return nil }
        return id
    }

    public func showLog() {
        guard let failure = programs.hostLog(open: control.address), let file = HostLog.write(failure) else { return }
        NSWorkspace.shared.open(file)
    }
}
