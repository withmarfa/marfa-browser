import AVFoundation
import Foundation
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct PlaybackTests {
    private func sound(seconds: Int = 4) throws -> (url: URL, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "playback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "tone.wav")
        try WaveformLevelsTests.tone(seconds: seconds, loudFirstHalf: false, silent: true).write(to: url)
        return (url, folder)
    }

    @Test func playingFollowsThePlayersOwnState() async throws {
        let (url, folder) = try sound()
        defer { try? FileManager.default.removeItem(at: folder) }
        let playback = Playback(url: url)
        playback.player.isMuted = true
        #expect(!playback.isPlaying)

        playback.toggle()
        try await reach { playback.isPlaying }
        #expect(playback.isPlaying)

        playback.player.pause()
        try await reach { !playback.isPlaying }
        #expect(!playback.isPlaying)

        playback.player.play()
        try await reach { playback.isPlaying }
        #expect(playback.isPlaying)

        playback.toggle()
        try await reach { !playback.isPlaying }
        #expect(!playback.isPlaying)
    }

    @Test func aRecordingThatPlaysToItsEndShowsPlayAndStartsOver() async throws {
        let (url, folder) = try sound(seconds: 1)
        defer { try? FileManager.default.removeItem(at: folder) }
        let playback = Playback(url: url)
        playback.player.isMuted = true
        try await reach { playback.duration > 0 }
        let nearEnd = playback.duration - 0.2
        playback.seek(to: nearEnd)
        try await reach { playback.player.currentTime().seconds >= nearEnd - 0.05 }
        playback.toggle()
        try await reach { playback.isPlaying }
        try await reach { !playback.isPlaying }
        #expect(!playback.isPlaying)
        try await reach { playback.player.currentTime().seconds < 0.1 }
        #expect(playback.player.currentTime().seconds < 0.1)
    }

    @Test func aSpeedChosenWhilePausedStartsPlayingAtThatSpeed() async throws {
        let (url, folder) = try sound()
        defer { try? FileManager.default.removeItem(at: folder) }
        let playback = Playback(url: url)
        playback.player.isMuted = true
        playback.setSpeed(1.5)
        playback.toggle()
        try await reach { playback.isPlaying }
        #expect(playback.player.rate == 1.5)
        playback.setSpeed(2)
        #expect(playback.player.rate == 2)
        #expect(playback.speed == 2)
        playback.toggle()
    }
}
