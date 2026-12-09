import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// The setup window, laid out in a hosting view that is never shown.
@MainActor @Suite struct SetupWindowTests {
    private static let shortReason = "Move Marfa Browser to Applications first."
    private static let longReason =
        "This build installs Marfa only into a test folder, and none is set. Set the folder the build's scheme names, "
        + "then open the window again, or move the build to Applications and run it from there."

    private func window(textSize: CGFloat, room: CGFloat?, under: String = shortReason) -> some View {
        SetupWindow(
            title: Text(verbatim: "Set up Marfa on this Mac"),
            say: Text(verbatim: "Marfa Browser installs Marfa and starts it. You choose the owner next."),
            step: 0, under: under, isRefusal: true,
            last: SetupLastLine(link: Text(verbatim: "Back"), isCancel: true) {}
        ) {
            SurfaceGroup {
                SurfaceRow(Text(verbatim: "Its files"), detail: Text(verbatim: "In marfa-server, in your home folder."))
                SurfaceRow(Text(verbatim: "At login"), detail: Text(verbatim: "It starts when you log in."))
                SurfaceRow(Text(verbatim: "Others"), detail: Text(verbatim: "Only this Mac can reach it."))
            }
        } actions: {
            CommandButton(.main, minimumWidth: PartSize.setupCommand, action: {}) { Text(verbatim: "Install") }
        }
        .interfaceTextSize(textSize)
        .environment(\.setupWindowRoom, room)
    }

    private func height(of view: some View) -> CGFloat {
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }

    /// The height the window takes once it has measured its words, as it does in its first moments on the screen.
    private func settledHeight(of view: some View) -> CGFloat {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.contentView = host
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            host.setFrameSize(host.fittingSize)
        }
        return host.fittingSize.height
    }

    @Test func aReasonThatNeedsMoreRoomMakesTheWindowTallerToHoldIt() {
        #expect(settledHeight(of: window(textSize: TextStyle.baseSize, room: nil)) == PartSize.setupWindowHeight)
        #expect(
            settledHeight(of: window(textSize: TextStyle.baseSize, room: nil, under: Self.longReason))
                > PartSize.setupWindowHeight)
    }

    @Test func aTallReasonNeverMakesTheWindowTallerThanItsRoom() {
        #expect(
            settledHeight(of: window(textSize: TextStyle.baseSize, room: 520, under: Self.longReason)) <= 520)
    }

    @Test func atTheBaseTextSizeEveryStepIsTheDesignsHeight() {
        #expect(height(of: window(textSize: TextStyle.baseSize, room: nil)) == PartSize.setupWindowHeight)
        #expect(height(of: window(textSize: TextStyle.baseSize, room: 900)) == PartSize.setupWindowHeight)
    }

    @Test(arguments: [CGFloat(20), 24])
    func aLargeTextSizeNeverMakesTheWindowTallerThanItsRoom(textSize: CGFloat) {
        #expect(height(of: window(textSize: textSize, room: nil)) > 700)
        #expect(height(of: window(textSize: textSize, room: 700)) <= 700)
    }
}
