import SwiftUI
import Testing

@testable import BrowserDesign

@Suite struct CommandTests {
    @Test func everyCommandHasItsOwnWords() {
        let words = Command.allCases.map(\.words)
        #expect(Set(words).count == words.count)
    }

    @Test func aCommandThatIsNotDestructiveHasNoRole() {
        for command in Command.allCases where !command.isDestructive {
            #expect(command.role == nil)
        }
    }

    @Test func aDestructiveActionInTheSelectionBarNeverCarriesItsWord() {
        #expect(!SelectionAction(.moveToBin, showsWord: true) {}.showsWord)
        #expect(SelectionAction(.restore, showsWord: true) {}.showsWord)
    }
}
