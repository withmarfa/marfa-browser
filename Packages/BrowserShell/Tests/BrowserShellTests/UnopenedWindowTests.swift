import SwiftUI
import Testing

@testable import BrowserShell

@MainActor
struct UnopenedWindowTests {
    private typealias Window = UnopenedWindow<EmptyView>

    @Test func theMessageShowsWhenNoSetupWindowIsOpen() {
        for isActive in [false, true] {
            #expect(Window.showsMessage(setupShown: false, isActive: isActive, appIsActive: true))
        }
    }

    @Test func theMessageShowsWhenTheWindowComesInFrontOfTheSetupWindow() {
        #expect(Window.showsMessage(setupShown: true, isActive: true, appIsActive: true))
    }

    @Test func theMessageShowsWhileThePersonIsInAnotherApp() {
        #expect(Window.showsMessage(setupShown: true, isActive: false, appIsActive: false))
    }

    @Test func theMessageStaysQuietWhileTheSetupWindowIsInFront() {
        #expect(!Window.showsMessage(setupShown: true, isActive: false, appIsActive: true))
    }
}
