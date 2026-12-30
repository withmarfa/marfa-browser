import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import MarfaConnection

@MainActor
struct AlbumCoverSpeedTests {
    /// Each song is in a playlist, then an album with no picture, then the album that lends it one.
    @Test func findingASongsAlbumTakesWellUnderAMillisecond() async throws {
        let count = 300
        let songs = (0..<count).map { AlbumCoverTests.song("s\($0)") }
        let held =
            songs + [AlbumCoverTests.item("p", "apple-music.playlist")]
            + (0..<count / 10).flatMap {
                [
                    AlbumCoverTests.album("bare\($0)", picture: nil), AlbumCoverTests.album("al\($0)"),
                ]
            }
        let links = songs.enumerated().flatMap { at, song in
            [
                AlbumCoverTests.link(song.id, "p", at: 1), AlbumCoverTests.link(song.id, "bare\(at / 10)", at: 2),
                AlbumCoverTests.link(song.id, "al\(at / 10)", at: 3),
            ]
        }
        let (_, details) = AlbumCoverTests.details(held, links)
        var found = 0
        let clock = ContinuousClock()
        let elapsed = try await clock.measure {
            for song in songs {
                if case .album = try await details.cover(of: song.id).cover { found += 1 }
            }
        }
        #expect(found == count)
        let each = elapsed / count
        print("Album cover: \(each) per song of \(count)")
        expectWithinSpeedLimit(each, .milliseconds(1))
    }
}
