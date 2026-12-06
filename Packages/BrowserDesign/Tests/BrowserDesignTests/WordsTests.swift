import Foundation
import Testing

@testable import BrowserDesign

@Suite struct WordsTests {
    private let british = Locale(identifier: "en_GB")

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
        #expect(string(Words.itemsSelected(3)) == "3 Items Selected")
        #expect(string(Words.itemsSelected(1)) == "1 Item Selected")
        #expect(string(Words.changesWaiting(1)) == "1 change waiting to send")
        #expect(string(Words.changesWaiting(3)) == "3 changes waiting to send")
        #expect(string(Words.deleteAlertTitle(3)) == "Delete 3 items permanently?")
        #expect(string(Words.goWithIt(12)) == "12 items go with it.")
        #expect(string(Words.restoreFor(days: 60)) == "You can restore them for 60 days.")
        #expect(string(Words.binKeeps(days: 60)) == "Items are deleted permanently after 60 days.")
        #expect(string(Words.binExpires(inDays: 60)) == "In 60 days")
        #expect(string(Words.movesToBin(inDays: 26)) == "Moves to the bin in 26 days")
        #expect(string(Words.addFiles(count: 2)) == "Add 2 Files")
    }

    @Test func aLargeCountTakesAThousandsSeparator() {
        #expect(string(Words.itemsSelected(4812)) == "4,812 Items Selected")
    }

    @Test func aNameGoesIntoItsSentence() {
        #expect(string(Words.binAlertTitle("Kitchen refit plan")) == "Move “Kitchen refit plan” to the bin?")
        #expect(string(Words.willOverwrite("Raindrop.io")) == "Raindrop.io will overwrite changes made here.")
        #expect(string(Words.updated("today at 09:16")) == "Updated today at 09:16")
        #expect(string(Words.edited("today at 09:14")) == "Edited today at 09:14")
        #expect(string(Words.saved("yesterday at 18:52")) == "Saved yesterday at 18:52")
        #expect(string(Words.recorded("yesterday at 11:48")) == "Recorded yesterday at 11:48")
        #expect(string(Words.page(1, of: 3)) == "1 of 3")
    }

    @Test func aCommandThatAsksForMoreEndsInAnEllipsis() {
        for words in Words.allCases where String(describing: words).hasSuffix("Command") {
            #expect(words.string.hasSuffix("…"), "\(words.rawValue) is a command that asks, with no ellipsis")
        }
    }

    @Test func noButtonEndsInAnEllipsisOrAFullStop() {
        for words in Words.allCases where words.rawValue.hasPrefix("button.") || words.rawValue.hasPrefix("tip.") {
            #expect(!words.string.hasSuffix("…") && !words.string.hasSuffix("."))
        }
    }

    private func string(_ resource: LocalizedStringResource) -> String {
        var resource = resource
        resource.locale = british
        return String(localized: resource)
    }

    private func catalogKeys() throws -> Set<String> {
        let bundle = DesignResources.bundle
        var keys = Set<String>()
        for kind in ["strings", "stringsdict"] {
            guard
                let url = bundle.url(
                    forResource: "Localizable", withExtension: kind, subdirectory: nil, localization: "en")
            else { continue }
            let table = try #require(NSDictionary(contentsOf: url) as? [String: Any])
            keys.formUnion(table.keys)
        }
        return keys
    }
}
