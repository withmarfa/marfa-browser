import AppKit
import BrowserCore
import Observation
import SwiftUI
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// What the app hands to a browser window goes only to the one with the keyboard.
    ///
    /// Browser windows share one navigation hub. Each window here is made but never shown, and says whether it has the
    /// keyboard through the environment.
    @MainActor @Suite(.serialized) struct HandedRequestsTests {
        @MainActor @Observable final class Keyboard {
            var active: Bool

            init(_ active: Bool) { self.active = active }
        }

        private struct Root: View {
            let model: ShellModel
            let keyboard: Keyboard

            var body: some View {
                Color.clear
                    .takesHandedRequests(model: model)
                    .environment(\.appearsActive, keyboard.active)
            }
        }

        private func makeWindow(_ model: ShellModel, _ keyboard: Keyboard) -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: Root(model: model, keyboard: keyboard))
            return window
        }

        private func pass(_ windows: [NSWindow]) {
            for window in windows {
                window.layoutIfNeeded()
                window.displayIfNeeded()
            }
        }

        /// Lets the windows run for a moment, then waits until `reached` holds.
        private func settle(_ windows: [NSWindow], until reached: () -> Bool = { true }) async throws {
            for _ in 0..<5 {
                pass(windows)
                try await Task.sleep(for: .milliseconds(20))
            }
            try await reach {
                if reached() { return true }
                pass(windows)
                return false
            }
        }

        @Test func aProblemAndThePaletteGoToTheWindowWithTheKeyboard() async throws {
            let rig = Rig(place: .home)
            let behind = ShellModel(services: rig.model.services, backend: rig.backend, defaults: rig.defaults)
            let windows = [makeWindow(behind, Keyboard(false)), makeWindow(rig.model, Keyboard(true))]
            try await settle(windows)

            rig.hub.tell("Couldn’t add it.")
            rig.hub.askForPalette(.commands)
            try await settle(windows) { rig.model.notice != nil && rig.model.palette.isShown }

            #expect(rig.model.notice?.text == "Couldn’t add it.")
            #expect(behind.notice == nil)
            #expect(!behind.palette.isShown)
            #expect(rig.hub.problemRequest == nil)
            #expect(rig.hub.paletteRequest == nil)
            for window in windows { window.close() }
        }

        @Test func aRequestWaitsUntilAWindowHasTheKeyboard() async throws {
            let rig = Rig(place: .home)
            let keyboard = Keyboard(false)
            let window = makeWindow(rig.model, keyboard)
            try await settle([window])

            rig.hub.tell("Couldn’t add it.")
            try await settle([window])
            #expect(rig.model.notice == nil)
            #expect(rig.hub.problemRequest == "Couldn’t add it.")

            keyboard.active = true
            try await settle([window]) { rig.model.notice != nil }
            #expect(rig.model.notice?.text == "Couldn’t add it.")
            #expect(rig.hub.problemRequest == nil)
            window.close()
        }
    }
}
