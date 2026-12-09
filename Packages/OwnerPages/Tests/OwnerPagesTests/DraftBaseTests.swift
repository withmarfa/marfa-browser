import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private func source(_ name: String) -> String {
    #"{"data":[{"source":"reader","name":"\#(name)","name_from":"set","mark":null}]}"#
}

private func config(signIn: String, addresses: [String]) -> String {
    let list = addresses.map { "\"\($0)\"" }.joined(separator: ",")
    return
        #"{"instance_id":"\#(instance)","enforcement":{},"enforcement_revision":"r1","types_without_writer":[],"secrets_set":[],"sign_in_address":"\#(signIn)","addresses":[\#(list)]}"#
}

/// Drafts that hold no version: a part the owner left alone follows the Marfa, and only what they changed is sent.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct DraftBaseTests {
    @Test func anUntouchedSourceNameFollowsTheMarfaAndIsNotSaved() async throws {
        let held = Mutex("Reader")
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/sources" ? .ok(source(held.withLock { $0 })) : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let sources = SourcesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await sources.reload()
        sources.beginRenaming(try #require(sources.sources.first))
        held.withLock { $0 = "Feed reader" }
        await sources.reload()

        #expect(!sources.hasUnsavedDraft)
        #expect(await sources.saveDraft() == nil)
        #expect(scripted.writes.isEmpty)
        #expect(sources.nameDraft == "Feed reader")
    }

    @Test func anUntouchedAddressListFollowsTheMarfaAndIsNotSent() async throws {
        let held = Mutex(config(signIn: "https://marfa.example.com", addresses: ["https://a.example.com"]))
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/config" && request.method == "GET"
                ? .ok(held.withLock { $0 }) : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let addresses = AddressesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await addresses.reload()
        addresses.signInDraft = "https://new.example.com"
        held.withLock {
            $0 = config(
                signIn: "https://marfa.example.com", addresses: ["https://a.example.com", "https://b.example.com"])
        }
        await addresses.reload()

        #expect(addresses.addressesDraft == "https://a.example.com\nhttps://b.example.com")
        #expect(addresses.change.addresses == nil)
        #expect(addresses.change.signInAddress == .set("https://new.example.com"))
    }

    @Test func anAppliedAddressChangeLeavesNoDraftWhenTheMarfaStoresItsPlainestSpelling() async throws {
        let held = Mutex(config(signIn: "https://marfa.example.com", addresses: ["https://a.example.com"]))
        let check =
            #"{"sign_in_address":"https://b.example.com","addresses":["https://a.example.com","https://b.example.com"],"requires_confirmation":false,"consequences":[],"next_steps":[]}"#
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config"): return .ok(held.withLock { $0 })
            case ("POST", "/config/address-check"): return .ok(check)
            case ("PATCH", "/config"):
                let stored = config(
                    signIn: "https://b.example.com", addresses: ["https://a.example.com", "https://b.example.com"])
                held.withLock { $0 = stored }
                return .ok(stored)
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let addresses = AddressesModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance, unsaved: unsaved))
        addresses.registerDrafts()
        await addresses.reload()
        addresses.signInDraft = "https://B.example.com/"
        addresses.addressesDraft = "https://a.example.com\nhttps://B.example.com:443/"

        await addresses.check()
        #expect(await addresses.apply())

        #expect(addresses.signInDraft == "https://b.example.com")
        #expect(addresses.addressesDraft == "https://a.example.com\nhttps://b.example.com")
        #expect(!addresses.hasUnsavedDraft)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
    }

    /// The Marfa's answer to a cleared field leaves the field out, and the page shows that even when the read after fails.
    private func clearing(
        _ edit: (AddressesModel) -> Void, answer: String
    ) async throws -> AddressesModel {
        let reads = Mutex(0)
        let check =
            #"{"sign_in_address":"https://marfa.example.com","addresses":["https://a.example.com"],"requires_confirmation":false,"consequences":[],"next_steps":[]}"#
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config"):
                let first = reads.withLock { count in
                    count += 1
                    return count == 1
                }
                return first
                    ? .ok(config(signIn: "https://marfa.example.com", addresses: ["https://a.example.com"]))
                    : .refusal(500, "internal_error")
            case ("POST", "/config/address-check"): return .ok(check)
            case ("PATCH", "/config"): return .ok(answer)
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let addresses = AddressesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await addresses.reload()
        edit(addresses)
        await addresses.check()
        #expect(await addresses.apply())
        #expect(reads.withLock { $0 } == 2)
        return addresses
    }

    @Test func aClearedSignInAddressIsNotShownAsSavedWhenTheReadAfterFails() async throws {
        let addresses = try await clearing(
            { $0.signInDraft = "" },
            answer:
                #"{"instance_id":"\#(instance)","enforcement":{},"enforcement_revision":"r1","types_without_writer":[],"secrets_set":[],"addresses":["https://a.example.com"]}"#
        )

        #expect(addresses.signInAddress == nil)
        #expect(addresses.signInDraft == "")
        #expect(!addresses.hasUnsavedDraft)
    }

    @Test func aClearedAddressListIsNotShownAsSavedWhenTheReadAfterFails() async throws {
        let addresses = try await clearing(
            { $0.addressesDraft = "" },
            answer:
                #"{"instance_id":"\#(instance)","enforcement":{},"enforcement_revision":"r1","types_without_writer":[],"secrets_set":[],"sign_in_address":"https://marfa.example.com"}"#
        )

        #expect(addresses.addresses.isEmpty)
        #expect(addresses.addressesDraft == "")
        #expect(!addresses.hasUnsavedDraft)
    }

    @Test func anAddressChangeIsNeverMadeBehindTheOwnersBackBeforeAQuit() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/config" && request.method == "GET"
                ? .ok(config(signIn: "https://marfa.example.com", addresses: [])) : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let addresses = AddressesModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance, unsaved: unsaved))
        addresses.registerDrafts()
        await addresses.reload()
        addresses.signInDraft = "https://new.example.com"

        let report = await unsaved.flushAll(reportShown: true)

        #expect(!report.canProceed)
        #expect(scripted.writes.isEmpty)
        #expect(addresses.signInDraft == "https://new.example.com")
    }
}
