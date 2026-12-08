import Foundation
import Testing

@testable import Setup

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

    @Test func aNameGoesIntoItsSentence() {
        #expect(Words.allowTitle("Marfa Browser") == "Allow Marfa Browser")
        #expect(Words.allowSay("mira.marfa.so").hasPrefix("Answer on the page at mira.marfa.so."))
        #expect(Words.readySay("localhost:8613") == "It runs on this Mac, at localhost:8613.")
        #expect(
            Words.refusalTooOld("0.0.129", oldest: "0.0.130")
                == "This Marfa runs Marfa 0.0.129. Update it to 0.0.130 or later, then try again.")
        #expect(Words.refusalNoMarfa("Marfa Browser") == "Marfa Browser can’t find a Marfa at this address.")
        #expect(Words.thisMacSay("Marfa Browser").hasPrefix("Marfa Browser installs Marfa and starts it."))
    }

    private func catalogKeys() throws -> Set<String> {
        let url = try #require(
            Words.catalog.url(
                forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "en"))
        let table = try #require(NSDictionary(contentsOf: url) as? [String: Any])
        return Set(table.keys.compactMap { $0 as String })
    }
}
