import Foundation
import Testing

@testable import OwnerPages

@Suite
struct ConnectorSignInLinkTests {
    @Test func aSecureWebAddressWithAHostOpens() {
        #expect(ConnectorSignInLink.opens(URL(string: "https://connector.example/sign-in?state=abc")!))
        #expect(ConnectorSignInLink.opens(URL(string: "HTTPS://connector.example/start")!))
    }

    @Test func anInsecureWebAddressIsRefused() {
        #expect(!ConnectorSignInLink.opens(URL(string: "http://connector.example/sign-in")!))
    }

    @Test func aFileAddressIsRefused() {
        #expect(!ConnectorSignInLink.opens(URL(string: "file:///Applications/Marfa%20Browser.app")!))
    }

    @Test func aScriptAddressIsRefused() {
        #expect(!ConnectorSignInLink.opens(URL(string: "javascript:alert(1)")!))
    }

    @Test func anAddressWithNoHostIsRefused() {
        #expect(!ConnectorSignInLink.opens(URL(string: "https:///sign-in")!))
        #expect(!ConnectorSignInLink.opens(URL(string: "https://")!))
    }
}
