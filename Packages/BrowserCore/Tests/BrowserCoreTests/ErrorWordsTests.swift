import Foundation
import Marfa
import Testing

@testable import BrowserCore

struct ErrorWordsTests {
    private static let coreWords =
        "the working copy is not whole: wait for the hydration under way to complete, or hydrate again"

    @Test func aCopyThatIsFillingIsToldInOurWordsNeverTheCores() {
        let reason = ErrorWords.reason(for: MarfaError.hydrationIncomplete(message: Self.coreWords))
        #expect(reason == ErrorWords.copyUpdating)
        #expect(!reason.contains("hydrat"))
        #expect(!reason.contains("working copy"))
    }

    @Test func aClosedCopyAndAnUnreachableMarfaAreToldInOurWords() {
        #expect(ErrorWords.reason(for: MarfaError.closed(message: "closed")) == ErrorWords.copyClosed)
        let offline = ErrorWords.reason(for: MarfaError.network(message: "offline"))
        #expect(offline.hasPrefix("This Mac could not reach the Marfa"))
    }

    @Test func aStoppedLookIsToldInOurWordsNeverTheCores() {
        let core = MarfaError.canceled(message: "the operation was canceled")
        let reason = ErrorWords.reason(for: core)
        #expect(reason == ErrorWords.stopped)
        #expect(!reason.contains(core.localizedDescription))
    }

    @Test func anErrorThatWordsItselfKeepsItsWords() {
        struct Worded: LocalizedError { var errorDescription: String? { "Its own words." } }
        #expect(ErrorWords.reason(for: Worded()) == "Its own words.")
    }

    @Test func anyOtherErrorReadsAsTheSystemSaysIt() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        #expect(ErrorWords.reason(for: error) == error.localizedDescription)
    }
}
