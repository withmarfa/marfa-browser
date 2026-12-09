import SwiftUI
import Testing

@testable import BrowserShell

struct UnopenedWindowTests {
    @Test func theMessageShowsWhenNoSetupWindowIsOpen() {
        #expect(UnopenedWindow<EmptyView>.showsMessage(setupShown: false, isActive: false))
        #expect(UnopenedWindow<EmptyView>.showsMessage(setupShown: false, isActive: true))
    }

    @Test func theMessageShowsWhenTheWindowComesInFrontOfTheSetupWindow() {
        #expect(UnopenedWindow<EmptyView>.showsMessage(setupShown: true, isActive: true))
    }

    @Test func theMessageStaysQuietWhileTheSetupWindowIsInFront() {
        #expect(!UnopenedWindow<EmptyView>.showsMessage(setupShown: true, isActive: false))
    }
}
