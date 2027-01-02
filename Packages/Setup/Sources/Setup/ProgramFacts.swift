import Foundation
import MarfaInstall

/// What This Mac goes by before it changes a program on this Mac: whether it is there, what it is linked to, its folder,
/// its release and what runs it.
///
/// This Mac reads a program again before it installs or removes it, or does what it asked about first, and does nothing
/// unless these are as it showed them. A program that only started, stopped or ran again is still the same.
enum ProgramFacts: Hashable, Sendable {
    case absent
    case unreadable
    /// The folder that keeps the data of a Marfa with nothing to run it.
    case kept(String)
    /// A Marfa whose folder is missing has no `address`.
    case marfa(
        folder: String, name: String, program: String, isFromHomebrew: Bool, release: String?, address: String?)
    /// A host linked to no Marfa has no `id` and no `origin`.
    case host(id: String?, origin: String?, folder: String?, release: String?)
    case bridge(BridgeServiceState, build: String?)

    init(_ state: MarfaState) {
        switch state {
        case .unknown, .notInstalled: self = .absent
        case .removed(let folder, _): self = .kept(folder.path(percentEncoded: false))
        case .missing(let found): self.init(found, nil)
        case .unreadable, .working(_, nil, _): self = .unreadable
        case .installed(let found, let status), .working(let found, let status?, _): self.init(found, status)
        }
    }

    private init(_ found: FoundMarfa, _ status: ServerStatus?) {
        self = .marfa(
            folder: found.folder.path(percentEncoded: false), name: found.name,
            program: found.program.path(percentEncoded: false), isFromHomebrew: found.isFromHomebrew,
            release: status?.release, address: status?.address)
    }

    init(_ status: ConnectorHostStatus?) {
        guard let status else {
            self = .absent
            return
        }
        self = .host(
            id: status.linked ? status.id : nil, origin: status.linked ? status.origin : nil, folder: status.files,
            release: status.release)
    }

    init(_ state: HostState) {
        switch state {
        case .installed(let status), .updating(let status, _), .removing(let status?): self.init(status)
        case .unreadable: self = .unreadable
        default: self = .absent
        }
    }
}
