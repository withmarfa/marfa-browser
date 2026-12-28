import AVFoundation
import Foundation
import Testing

@testable import BrowserShell

struct WaveformLevelsTests {
    @Test func aStretchIsAsLoudAsItsRootMeanSquareAndTheLoudestIsOne() {
        var builder = LevelBuilder(totalSamples: 6, stretches: 3)
        builder.add([0, 0, 16_384, -16_384, 32_767, -32_767])
        let levels = builder.finish()
        #expect(levels.count == 3)
        #expect(levels[0] == 0)
        #expect(abs(levels[1] - 0.5) < 0.001)
        #expect(levels[2] == 1)
    }

    @Test func aRecordingThatEndsEarlyLeavesTheStretchesItDidNotReachOff() {
        var builder = LevelBuilder(totalSamples: 100, stretches: 10)
        builder.add(Array(repeating: 1000, count: 35))
        #expect(builder.finish().count == 4)
    }

    @Test func silenceAndNothingGiveNoLoudness() {
        var silent = LevelBuilder(totalSamples: 20, stretches: 4)
        silent.add(Array(repeating: 0, count: 20))
        #expect(silent.finish() == [0, 0, 0, 0])
        #expect(LevelBuilder(totalSamples: 20, stretches: 4).finish().isEmpty)
    }

    @Test func aFileOfSoundIsReadIntoLevelsAndAFileThatIsNotSoundIsNot() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "levels-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sound = folder.appending(path: "tone.wav")
        try Self.tone(seconds: 2, loudFirstHalf: true).write(to: sound)
        let levels = try #require(await WaveformLevels.read(sound))
        #expect(levels.count > 100)
        #expect(levels.max() == 1)
        let half = levels.count / 2
        #expect(levels[..<half].reduce(0, +) > levels[half...].reduce(0, +) * 5)
        let notSound = folder.appending(path: "words.wav")
        try Data("not a sound".utf8).write(to: notSound)
        #expect(await WaveformLevels.read(notSound) == nil)
    }

    /// A 440 Hz tone at 8,000 samples a second, loud for the first half and quiet for the second,
    /// or all zero samples when `silent`, for tests that play it.
    static func tone(seconds: Int, loudFirstHalf: Bool, silent: Bool = false) -> Data {
        let rate = 8000
        let count = seconds * rate
        var data = Data("RIFF".utf8)
        func put(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        put(UInt32(36 + count * 2))
        data.append(Data("WAVEfmt ".utf8))
        put(16)
        put16(1)
        put16(1)
        put(UInt32(rate))
        put(UInt32(rate * 2))
        put16(2)
        put16(16)
        data.append(Data("data".utf8))
        put(UInt32(count * 2))
        for index in 0..<count {
            let gain = silent ? 0 : loudFirstHalf && index < count / 2 ? 0.9 : 0.05
            let value = Int16(sin(Double(index) * 2 * .pi * 440 / Double(rate)) * gain * 32_000)
            put16(UInt16(bitPattern: value))
        }
        return data
    }
}
