import MarfaInstall

/// What This Mac goes by before it changes a program on this Mac: whether it is there, what it is linked to, its folder
/// and its release.
///
/// This Mac reads a program again before it installs or removes it, or does what it asked about first, and does nothing
/// unless these are as it showed them. A program that only started, stopped or ran again is still the same.
enum ProgramFacts: Hashable, Sendable, Codable {
    case absent
    case unreadable
    case marfa(folder: String, name: String, release: String?, address: String)
    /// A host linked to no Marfa has no `id` and no `origin`.
    case host(id: String?, origin: String?, folder: String?, release: String?)
    case bridge(BridgeServiceState, build: String?)

    /// Whether this is what an install left.
    ///
    /// One that ends before its server first serves records no release.
    func isLeft(as left: ProgramFacts?) -> Bool {
        if case .marfa(let folder, let name, nil, let address) = left, case .marfa(folder, name, _, address) = self {
            return true
        }
        return self == left
    }

    init(_ state: MarfaState) {
        switch state {
        case .unknown, .notInstalled: self = .absent
        case .unreadable, .working(nil, _): self = .unreadable
        case .installed(let status), .working(let status?, _):
            self = .marfa(folder: status.dir, name: status.name, release: status.release, address: status.address)
        }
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
