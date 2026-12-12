import Foundation
import Testing

@testable import OwnerPages

@Suite
struct ServerLinkTests {
    @Test func aSecureWebAddressWithAHostOpens() throws {
        #expect(ServerLink.opens(try #require(URL(string: "https://connector.example/sign-in?state=abc"))))
        #expect(ServerLink.opens(try #require(URL(string: "HTTPS://connector.example/start"))))
    }

    @Test func anInsecureWebAddressIsRefused() throws {
        #expect(!ServerLink.opens(try #require(URL(string: "http://connector.example/sign-in"))))
    }

    @Test func aFileAddressIsRefused() throws {
        #expect(!ServerLink.opens(try #require(URL(string: "file:///Applications/Marfa%20Browser.app"))))
    }

    @Test func aScriptAddressIsRefused() throws {
        #expect(!ServerLink.opens(try #require(URL(string: "javascript:alert(1)"))))
    }

    @Test func anAddressWithNoHostIsRefused() throws {
        #expect(!ServerLink.opens(try #require(URL(string: "https:///sign-in"))))
        #expect(!ServerLink.opens(try #require(URL(string: "https://"))))
    }

    @Test func aPasskeyAddressOpensOnlyOnTheMarfasOwnHost() throws {
        let own = try #require(URL(string: "https://Mira.marfa.so/owner/passkeys/add?ticket=abc"))
        #expect(ServerLink.opens(own, onHost: "mira.marfa.so"))
        let other = try #require(URL(string: "https://elsewhere.example/owner/passkeys/add"))
        #expect(!ServerLink.opens(other, onHost: "mira.marfa.so"))
        let insecure = try #require(URL(string: "http://mira.marfa.so/owner/passkeys/add"))
        #expect(!ServerLink.opens(insecure, onHost: "mira.marfa.so"))
    }
}
