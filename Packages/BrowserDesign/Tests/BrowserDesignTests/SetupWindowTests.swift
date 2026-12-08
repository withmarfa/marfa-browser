import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// The setup window, laid out in a hosting view that is never shown.
@MainActor @Suite struct SetupWindowTests {
    private func window(textSize: CGFloat, room: CGFloat?) -> some View {
        SetupWindow(
            title: Text(verbatim: "Set up Marfa on this Mac"),
            say: Text(verbatim: "Marfa Browser installs Marfa and starts it. You choose the owner next."),
            step: 0, under: "Move Marfa Browser to Applications first.", isRefusal: true,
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
