import AVKit
import AppKit
import SwiftUI
import Testing

@MainActor
struct VideoPlayerLinkTests {
    /// Draws the system's video player.
    ///
    /// `VideoPlayer` is drawn by a subclass of AppKit's `AVPlayerView`, which the runtime finds only when AVKit is
    /// linked. Without it, drawing the player stops the process.
    @Test func theSystemPlayerDrawsInAWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true)
        let host = NSHostingView(rootView: VideoPlayer(player: AVPlayer()))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        #expect(host.subviews.isEmpty == false)
        window.contentView = nil
    }
}
