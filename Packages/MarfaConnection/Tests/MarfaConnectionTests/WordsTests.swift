import Foundation
import Marfa
import Testing

@testable import MarfaConnection

@Suite struct WordsTests {
    @Test func everyWordIsInTheCatalog() {
        for words in Words.allCases {
            let string = words.string
            #expect(string != words.rawValue, "\(words.rawValue) has no entry in the String Catalog")
            #expect(!string.isEmpty)
        }
    }

    @Test func theCatalogHoldsNoWordWithoutAName() throws {
        let named = Set(Words.allCases.map(\.rawValue)).union(Words.formattedKeys)
        #expect(try catalogKeys() == named)
    }

    @Test func aCountChoosesItsOwnForm() {
        #expect(Words.heldChanges(1) == "one change")
        #expect(Words.heldChanges(3) == "3 changes")
        #expect(Words.heldWaiting(1) == "One change has not reached your Marfa yet.")
        #expect(Words.heldWaiting(3) == "3 changes have not reached your Marfa yet.")
        #expect(Words.heldBehind(1).hasSuffix("will not send it either."))
        #expect(Words.heldBehind(2).hasPrefix("2 changes depend on"))
        #expect(Words.heldRefused(1) == "Your Marfa refused one change, so this Mac will not send it.")
        #expect(Words.heldSetAside(2) == "This Mac set aside 2 changes and will not send them.")
        #expect(Words.heldDiscardKeeps(1) == " and keeps the other one on this Mac")
        #expect(Words.heldDiscardKeeps(4) == " and keeps the other 4 on this Mac")
    }

    @Test func aNameGoesIntoItsSentence() {
        #expect(Words.addressPlainHTTP("http://a.example").hasPrefix("http://a.example is not encrypted"))
        #expect(Words.grantReadingType("note") == "reading items of type note")
        #expect(Words.heldList("a, b", or: "c") == "a, b or c")
        #expect(Words.signOutFailureLine("Title", reason: "Full") == "Title: Full")
    }

    private func catalogKeys() throws -> Set<String> {
        var keys = Set<String>()
        for kind in ["strings", "stringsdict"] {
            guard
                let url = Words.catalog.url(
                    forResource: "Localizable", withExtension: kind, subdirectory: nil, localization: "en")
            else { continue }
            let table = try #require(NSDictionary(contentsOf: url) as? [String: Any])
            keys.formUnion(table.keys)
        }
        return keys
    }
}

@Suite struct ReasonTests {
    @Test func aNetworkFailureIsToldInTheCatalogsWordsNeverThePackagesOwn() {
        let raw = "request to http://127.0.0.1:1 failed: the connection was refused"
        let reason = Connection.reason(for: MarfaError.network(message: raw))
        #expect(reason == Words.networkUnreachable.string)
        #expect(reason.first?.isUppercase == true)
        #expect(!reason.contains("127.0.0.1"))
    }
}
