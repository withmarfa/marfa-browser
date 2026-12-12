import Marfa
import Testing

@testable import OwnerPages

@Suite
struct OwnerPageShowsTests {
    @Test func contentAlreadyReadShowsAtOnceWhileItRefreshes() {
        #expect(OwnerPageShows.of(access: .open, load: .loading, hasContent: true) == .content)
        #expect(OwnerPageShows.of(access: .open, load: .notLoaded, hasContent: true) == .content)
    }

    @Test func aPageWithNothingReadWaitsForItsFirstRead() {
        #expect(OwnerPageShows.of(access: .open, load: .notLoaded, hasContent: false) == .reading)
        #expect(OwnerPageShows.of(access: .open, load: .loading, hasContent: false) == .reading)
    }

    @Test func aFinishedReadShowsItsContent() {
        #expect(OwnerPageShows.of(access: .open, load: .loaded, hasContent: false) == .content)
    }

    @Test func aFailedFirstReadShowsItsFailureInPlaceOfEmptyContent() {
        #expect(OwnerPageShows.of(access: .open, load: .failed(.offline), hasContent: false) == .failure(.offline))
        let lacking = OwnerPageAccess.needsPermission(.backupsManage)
        #expect(OwnerPageShows.of(access: lacking, load: .failed(.offline), hasContent: false) == .failure(.offline))
    }

    @Test func aFailedRefreshKeepsWhatIsHeldAndShowsItsFailureUnderIt() {
        #expect(OwnerPageShows.of(access: .open, load: .failed(.offline), hasContent: true) == .content)
    }

    @Test func aMarfaThatDoesNotAnswerShowsCachedContentOrItsMessage() {
        let access = OwnerPageAccess.notAnswering(lastAnswered: nil)
        #expect(OwnerPageShows.of(access: access, load: .loaded, hasContent: true) == .content)
        #expect(OwnerPageShows.of(access: access, load: .notLoaded, hasContent: false) == .message)
    }

    @Test func aSignInWithLessAccessShowsWhatItCanWithItsNotice() {
        let access = OwnerPageAccess.needsPermission(.backupsManage)
        #expect(OwnerPageShows.of(access: access, load: .notLoaded, hasContent: false) == .content)
    }

    @Test func aPageThatCannotOpenShowsItsMessageAlone() {
        #expect(OwnerPageShows.of(access: .opening, load: .notLoaded, hasContent: true) == .message)
        #expect(OwnerPageShows.of(access: .noMarfa, load: .notLoaded, hasContent: true) == .message)
        #expect(OwnerPageShows.of(access: .signedOut, load: .loaded, hasContent: true) == .message)
    }
}
