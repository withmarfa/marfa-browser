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

    private func catalogKeys() throws -> Set<String> {
        let url = try #require(
            Words.catalog.url(
                forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "en"))
        let table = try #require(NSDictionary(contentsOf: url) as? [String: Any])
        return Set(table.keys.compactMap { $0 as String })
    }
}
