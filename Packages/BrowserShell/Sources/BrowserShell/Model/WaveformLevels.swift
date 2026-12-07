import AVFoundation
import Foundation

/// How loud a recording is along its length, read once from the file for its waveform.
enum WaveformLevels {
    /// How many stretches the recording is cut into.
    ///
    /// The waveform takes as many bars as its width holds from these.
    static let stretches = 400
    /// The rate the recording is read at: enough for the loudness of speech and music, and cheap to decode.
    static let sampleRate = 8000

    /// The loudness of each stretch from 0 to 1, the loudest stretch being 1, or `nil` where the file cannot be read.
    ///
    /// It decodes the file once, off the caller's actor, and stops when its task is cancelled.
    @concurrent static func read(_ url: URL) async -> [Float]? {
        let asset = AVURLAsset(url: url)
        guard let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0,
            let track = try? await asset.loadTracks(withMediaType: .audio).first,
            let reader = try? AVAssetReader(asset: asset)
        else { return nil }
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                AVNumberOfChannelsKey: 1, AVSampleRateKey: sampleRate,
            ])
        guard reader.canAdd(output) else { return nil }
        let provider = reader.outputProvider(for: output)
        guard (try? reader.start()) != nil else { return nil }
        var builder = LevelBuilder(totalSamples: Int(seconds * Double(sampleRate)), stretches: stretches)
        do {
            while let ready = try await provider.next() {
                if Task.isCancelled {
                    reader.cancelReading()
                    return nil
                }
                ready.withUnsafeSampleBuffer { buffer in
                    guard let block = CMSampleBufferGetDataBuffer(buffer) else { return }
                    let length = CMBlockBufferGetDataLength(block)
                    var samples = [Int16](repeating: 0, count: length / MemoryLayout<Int16>.size)
                    let copied = samples.withUnsafeMutableBytes { bytes in
                        guard let base = bytes.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
                        return CMBlockBufferCopyDataBytes(
                            block, atOffset: 0, dataLength: bytes.count, destination: base)
                    }
                    if copied == kCMBlockBufferNoErr { builder.add(samples) }
                }
            }
        } catch {
            return nil
        }
        guard reader.status == .completed else { return nil }
        return builder.finish()
    }
}

/// Sums samples into stretches of equal length and gives each stretch's loudness as its root mean square.
struct LevelBuilder {
    private var squares: [Double]
    private var counts: [Int]
    private let perStretch: Int
    private var seen = 0

    /// Creates a builder for a recording of about `totalSamples` samples, cut into `stretches` stretches.
    init(totalSamples: Int, stretches: Int) {
        squares = Array(repeating: 0, count: max(stretches, 1))
        counts = Array(repeating: 0, count: max(stretches, 1))
        perStretch = max(1, totalSamples / max(stretches, 1))
    }

    mutating func add(_ samples: [Int16]) {
        for sample in samples {
            let stretch = min(seen / perStretch, squares.count - 1)
            let value = Double(sample) / 32768
            squares[stretch] += value * value
            counts[stretch] += 1
            seen += 1
        }
    }

    /// The loudness of each stretch from 0 to 1, the loudest being 1, and none when no sample was read.
    ///
    /// A stretch the recording did not reach is left off the end.
    func finish() -> [Float] {
        let reached = counts.lastIndex { $0 > 0 }.map { $0 + 1 } ?? 0
        let levels = (0..<reached).map { index in
            counts[index] > 0 ? (squares[index] / Double(counts[index])).squareRoot() : 0
        }
        guard let loudest = levels.max(), loudest > 0 else { return levels.map { _ in 0 } }
        return levels.map { Float($0 / loudest) }
    }
}
