import Foundation
import Marfa
import Testing
import enum BrowserCore.ErrorWords

@testable import BrowserShell

/// The shell’s words, named apart from the Words that BrowserCore and BrowserDesign export.
typealias ShellWords = Words

@Suite struct WordsTests {
    @Test func everyWordIsInTheCatalog() {
        for words in Words.allCases {
            let string = words.string
            #expect(string != words.rawValue, "\(words.rawValue) has no entry in the String Catalog")
            #expect(!string.isEmpty)
        }
    }

    @Test func theCoresWordsForACopyThatIsFillingAreNeverShown() {
        let core = "the working copy is not whole: wait for the hydration under way to complete, or hydrate again"
        let error = MarfaError.hydrationIncomplete(message: core)
        for text in [ShellWords.reason(error), ShellWords.makingProblem(error)] {
            #expect(text == ErrorWords.copyUpdating)
            #expect(!text.contains("hydrat"))
        }
        #expect(ShellWords.reason(MarfaError.closed(message: "closed")) == ErrorWords.copyClosed)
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
