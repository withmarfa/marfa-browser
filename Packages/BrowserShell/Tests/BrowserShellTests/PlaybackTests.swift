import AVFoundation
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct PlaybackTests {
    private func sound(seconds: Int = 4) throws -> (url: URL, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "playback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "tone.wav")
        try WaveformLevelsTests.tone(seconds: seconds, loudFirstHalf: true).write(to: url)
        return (url, folder)
    }

    /// Lets the main actor run until `condition` holds, for up to ten seconds.
    private func until(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func playingFollowsThePlayersOwnState() async throws {
        let (url, folder) = try sound()
        defer { try? FileManager.default.removeItem(at: folder) }
        let playback = Playback(url: url)
        #expect(!playback.isPlaying)

        playback.toggle()
        try await until { playback.isPlaying }
        #expect(playback.isPlaying)

        playback.player.pause()
        try await until { !playback.isPlaying }
        #expect(!playback.isPlaying)

        playback.player.play()
        try await until { playback.isPlaying }
        #expect(playback.isPlaying)

        playback.toggle()
        try await until { !playback.isPlaying }
        #expect(!playback.isPlaying)
    }

    @Test func aRecordingThatPlaysToItsEndShowsPlayAndStartsOver() async throws {
        let (url, folder) = try sound(seconds: 1)
        defer { try? FileManager.default.removeItem(at: folder) }
        let playback = Playback(url: url)
        try await until { playback.duration > 0 }
        playback.seek(to: playback.duration - 0.2)
        try await Task.sleep(for: .milliseconds(200))
        playback.toggle()
        try await until { playback.isPlaying }
        try await until { !playback.isPlaying }
        #expect(!playback.isPlaying)
        try await until { playback.player.currentTime().seconds < 0.1 }
        #expect(playback.player.currentTime().seconds < 0.1)
    }

    @Test func aSpeedChosenWhilePausedStartsPlayingAtThatSpeed() async throws {
        let (url, folder) = try sound()
        defer { try? FileManager.default.removeItem(at: folder) }
        let playback = Playback(url: url)
        playback.setSpeed(1.5)
        playback.toggle()
        try await until { playback.isPlaying }
        #expect(playback.player.rate == 1.5)
        playback.setSpeed(2)
        #expect(playback.player.rate == 2)
        #expect(playback.speed == 2)
        playback.toggle()
    }
}
