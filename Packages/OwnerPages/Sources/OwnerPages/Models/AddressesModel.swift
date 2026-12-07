import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Observation

/// The addresses the Marfa is reached at: the one sign-in uses and the others it answers to.
///
/// A change is checked first. The Marfa says what it would do, including what stops working at the old address, and the
/// change is made only after the owner has seen that and chosen to go on.
@MainActor @Observable
public final class AddressesModel: OwnerDraftHolding {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var signInAddress: String?
    public private(set) var addresses: [String] = []
    /// What the owner typed.
    ///
    /// A refused check or change keeps it.
    public var signInDraft = ""
    public var addressesDraft = ""
    /// What the Marfa said about the change the owner asked to check.
    public private(set) var checked: AddressChangeCheck?
    public private(set) var problem: OwnerFailure?
    /// What the last change left for the owner to do.
    public private(set) var after: Components.Schemas.SignInMove?

    private let context: OwnerContext
    private var slot = DraftSlot()

    public init(context: OwnerContext) {
        self.context = context
    }

    public var allowance: OwnerAllowance { context.allowance(of: .configManage) }
    public var canChange: Bool { allowance.isAllowed }

    public func reload() async {
        guard canChange else { return }
        if signInAddress == nil && addresses.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.config() }) {
        case .success(let read):
            let held = (read[.signInAddress], read[.addresses] ?? [])
            // A field the owner left alone takes what the Marfa holds now; one they changed stays as typed.
            if change.signInAddress == nil { signInDraft = held.0 ?? "" }
            if change.addresses == nil { addressesDraft = held.1.joined(separator: "\n") }
            signInAddress = held.0
            addresses = held.1
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    public var hasUnsavedDraft: Bool { change != AddressChange() }

    public func registerDrafts() { slot.register("Addresses", holder: self, in: context) }

    @discardableResult public func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Answers that an address change is not made, before the app quits.
    ///
    /// An address change is never made behind the owner's back: it is checked and shown to them first, and moving the
    /// sign-in address asks them to confirm it is them.
    public func saveDraft() async -> OwnerFailure? {
        guard hasUnsavedDraft else { return nil }
        return .rejected(
            String(
                localized: "The address change isn’t made yet. Check it and make it, or discard it first.",
                bundle: .module))
    }

    /// What the owner asked for, against what the Marfa holds.
    var change: AddressChange {
        var change = AddressChange()
        let sign = signInDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if sign != (signInAddress ?? "") { change.signInAddress = sign.isEmpty ? .clear : .set(sign) }
        let lines = addressesDraft.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if lines != addresses { change.addresses = lines.isEmpty ? .clear : .set(lines) }
        return change
    }

    /// Asks the Marfa what the change would do, writing nothing.
    public func check() async {
        guard canChange else { return }
        problem = nil
        checked = nil
        let asked = change
        guard asked != AddressChange() else { return }
        switch await context.call({ server throws(MarfaError) in try await Client(server).check(asked) }) {
        case .success(let read): checked = read
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Makes the change the last check described.
    ///
    /// It does nothing until a check has been read. Once made, each field it changed shows the address as the Marfa stores
    /// it, in its plainest spelling, unless the owner typed in that field while the change was being made.
    @discardableResult
    public func apply() async -> Bool {
        guard canChange, let checked else { return false }
        problem = nil
        let instance = context.instanceID
        let sent = (signIn: signInDraft, addresses: addressesDraft)
        switch await context.call({ server throws(MarfaError) in
            try await Client(server).apply(checked, expecting: instance)
        }) {
        case .success(let saved):
            after = saved.signInMoved
            self.checked = nil
            // The answer leaves a cleared field out, so a field the change named takes the answer even when it is empty.
            if checked.change.signInAddress != nil { signInAddress = saved.signInAddress }
            if checked.change.addresses != nil { addresses = saved.addresses ?? [] }
            if checked.change.signInAddress != nil, signInDraft == sent.signIn { signInDraft = signInAddress ?? "" }
            if checked.change.addresses != nil, addressesDraft == sent.addresses {
                addressesDraft = addresses.joined(separator: "\n")
            }
            await reload()
            return true
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return false
        }
    }

    public func discardDraft() {
        signInDraft = signInAddress ?? ""
        addressesDraft = addresses.joined(separator: "\n")
        checked = nil
        problem = nil
    }
}

/// How the Marfa is linked to Marfa Cloud, and the steps that start or end the link.
@MainActor @Observable
public final class CloudLinkModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var link: CloudLink?
    public private(set) var problem: OwnerFailure?
    public private(set) var isWorking = false

    private let context: OwnerContext

    public init(context: OwnerContext) {
        self.context = context
    }

    public var allowance: OwnerAllowance { context.allowance(of: .configManage) }
    public var canChange: Bool { allowance.isAllowed }

    public func reload() async {
        guard canChange else { return }
        if link == nil { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.cloudLink() }) {
        case .success(let read):
            link = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    /// Starts the link. `signInAddress` and `confirmingMove` follow what the Marfa asked the owner about the sign-in address.
    public func start(signInAddress: CloudSignInAddressChoice? = nil, confirmingMove: Bool = false) async {
        guard canChange, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.startCloudLink(
                signInAddress: signInAddress, confirmingSignInAddressChange: confirmingMove, expecting: instance)
        }) {
        case .success(let read): link = read
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Ends the link.
    public func unlink(confirmingMove: Bool = false) async {
        guard canChange, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.unlinkCloud(confirmingSignInAddressChange: confirmingMove, expecting: instance)
        }) {
        case .success:
            await reload()
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }
}
