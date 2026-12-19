import AppKit
import MarfaInstall
import SwiftUI
import TestSupport
import Testing

@testable import Setup

/// S13c, which asks whether to install a release whose proof of who made it could not be downloaded, in a real window
/// that is made but never shown: Return is Try Again, which installs only with the proof, and Esc is Cancel.
@MainActor @Suite(.serialized) struct ProofQuestionKeyboardTests {
    private func open() async throws -> (SetupFlow, SteppedInstaller, NSWindow) {
        let installer = SteppedInstaller()
        let flow = flow(installer: installer)
        flow.setUpOne()
        flow.chooseThisMac()
        let run = Task { await flow.install(using: FakeBrowser().open) }
        try await reach { flow.step == .installing }
        installer.send(.progress(.downloading(release: "0.0.157")))
        installer.send(.fail(marfaProofUnavailable))
        await run.value
        let window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 700), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SetupStepView(flow: flow, browser: FakeBrowser().open))
        try await settle(window)
        return (flow, installer, window)
    }

    /// Presses a key as AppKit delivers it: the key window is offered it as a key equivalent first.
    private func press(_ characters: String, code: UInt16, in window: NSWindow) async throws {
        pass(window)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
            if type == .keyDown, window.performKeyEquivalent(with: event) { continue }
            window.sendEvent(event)
        }
        try await settle(window)
    }

    @Test func returnTriesAgainWithTheProof() async throws {
        let (flow, installer, window) = try await open()
        defer { window.close() }

        try await press("\r", code: 36, in: window)
        try await reach { installer.installCount == 2 }

        #expect(installer.proofRequired == [true, true])
        installer.send(.fail(marfaProofUnavailable))
        try await reach { flow.step != .installing }
    }

    @Test func escapeCancelsAndInstallsNothing() async throws {
        let (flow, installer, window) = try await open()
        defer { window.close() }

        try await press("\u{1B}", code: 53, in: window)

        #expect(flow.step == .thisMac)
        #expect(installer.installCount == 1)
    }
}

private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
