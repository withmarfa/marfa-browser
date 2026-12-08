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
        #expect(string(Words.selectedCount(3)) == "3 Selected")
        #expect(string(Words.changesWaiting(1)) == "1 change waiting to send")
        #expect(string(Words.changesWaiting(3)) == "3 changes waiting to send")
        #expect(string(Words.deleteAlertTitle(3)) == "Delete 3 items permanently?")
        #expect(string(Words.goWithIt(12)) == "12 items go with it.")
        #expect(string(Words.restoreFor(days: 60, items: 2)) == "You can restore them for 60 days.")
        #expect(string(Words.restoreFor(days: 60, items: 1)) == "You can restore it for 60 days.")
        #expect(string(Words.restoreFor(days: 1, items: 1)) == "You can restore it for 1 day.")
        #expect(string(Words.changesNotTaken(1)) == "Marfa didn’t take 1 change")
        #expect(string(Words.changesNotTaken(2)) == "Marfa didn’t take 2 changes")
        #expect(string(Words.changesNotAccepted(2)) == "2 changes not accepted")
        #expect(string(Words.itemCount(1)) == "1 item")
        #expect(string(Words.itemCount(23)) == "23 items")
        #expect(string(Words.andMore(2)) == "2 more")
        #expect(string(Words.andMoreUncounted.text) == "And more")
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
        #expect(string(Words.catchUp(1240, of: 4812)) == "1,240 of 4,812 items")
        #expect(string(Words.startedAt("09:14")) == "Started at 09:14")
        #expect(string(Words.notAcceptedRequired("Species")) == "Not accepted: Species is required")
    }

    @Test func theWordsFollowTheDesignsCopy() {
        #expect(Words.emptyMarfaDetail.string == "Add files, install a plugin or connect an agent to begin.")
        #expect(Words.in90Days.string == "In 90 Days")
        #expect(Words.search.string == "Search")
        #expect(Words.allTab.string == "All")
        #expect(Words.filterTagged.string == "Tagged")
        #expect(Words.filterSource.string == "Source")
        #expect(Words.keptOnThisMac.string == "They are kept on this Mac. Nothing else is waiting.")
        #expect(Words.changedElsewhere.string == "Changed somewhere else too. Marfa kept a copy.")
        #expect(Words.restore.string == "Restore")
        #expect(Words.moveToBin.string == "Move to Bin")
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
