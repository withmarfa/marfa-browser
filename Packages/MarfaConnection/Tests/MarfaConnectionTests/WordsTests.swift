import Foundation
import Marfa
import Testing
import enum BrowserCore.ErrorWords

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
        #expect(reason == ErrorWords.reason(for: MarfaError.network(message: "offline")))
        #expect(reason.first?.isUppercase == true)
        #expect(!reason.contains("127.0.0.1"))
    }

    @Test func aCopyThatIsFillingIsToldInTheCatalogsWordsNeverTheCores() {
        let raw = "the working copy is not whole: wait for the hydration under way to complete, or hydrate again"
        let reason = Connection.reason(for: MarfaError.hydrationIncomplete(message: raw))
        #expect(reason == ErrorWords.copyUpdating)
        #expect(!reason.contains("hydrat"))
    }
}
