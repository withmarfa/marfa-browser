import SwiftUI
import Testing

@testable import BrowserDesign

@Suite struct CommandTests {
    @Test func everyCommandHasItsOwnWords() {
        let words = Command.allCases.map(\.words)
        #expect(Set(words).count == words.count)
    }

    @Test func theDestructiveCommandsAreTheOnesThatDeleteOrRemove() {
        let destructive = Set(Command.allCases.filter(\.isDestructive))
        #expect(destructive == [.moveToBin, .delete, .deleteView, .remove, .emptyBin])
        for command in destructive {
            #expect(command.symbol == .bin)
            #expect(command.role == .destructive)
        }
    }

    @Test func aCommandThatIsNotDestructiveHasNoRole() {
        for command in Command.allCases where !command.isDestructive {
            #expect(command.role == nil)
        }
    }

    @Test func theSharedCommandsKeepOneSymbol() {
        #expect(Command.copyLink.symbol == .copy)
        #expect(Command.addToCollection.symbol == .collection)
        #expect(Command.collections.symbol == .collection)
        #expect(Command.yourMarfa.symbol == .gear)
        #expect(Command.quickAdd.symbol == .bolt)
    }

    @Test func aDestructiveActionInTheSelectionBarNeverCarriesItsWord() {
        #expect(!SelectionAction(.moveToBin, showsWord: true) {}.showsWord)
        #expect(SelectionAction(.restore, showsWord: true) {}.showsWord)
    }
}
