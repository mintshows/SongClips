import AVFoundation
import Accelerate

/// Loudness over time for the waveform and the "loudest part" suggestion.
struct Waveform: Sendable, Equatable {
    /// RMS level per bin, 0...1 (normalized to the loudest bin).
    var levels: [Float]
    var duration: Double

    static let empty = Waveform(levels: [], duration: 0)

    /// Reads the audio file and makes `bins` levels. Runs off the main thread.
    static func load(from url: URL, bins: Int = 800) async throws -> Waveform {
        try await Task.detached(priority: .userInitiated) { try read(url, bins: bins) }.value
    }

    static func read(_ url: URL, bins: Int) throws -> Waveform {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let total = file.length
        guard total > 0, bins > 0 else { return .empty }
        let framesPerBin = AVAudioFrameCount(max(1, (total + Int64(bins) - 1) / Int64(bins)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesPerBin) else { return .empty }

        var levels: [Float] = []
        levels.reserveCapacity(bins)
        while file.framePosition < total {
            try file.read(into: buffer, frameCount: framesPerBin)
            let count = vDSP_Length(buffer.frameLength)
            guard count > 0, let channels = buffer.floatChannelData else { break }
            var sum: Float = 0
            for c in 0..<Int(format.channelCount) {
                var rms: Float = 0
                vDSP_rmsqv(channels[c], 1, &rms, count)
                sum += rms
            }
            levels.append(sum / Float(format.channelCount))
        }
        let peak = levels.max() ?? 0
        if peak > 0 { levels = levels.map { $0 / peak } }
        return Waveform(levels: levels, duration: Double(total) / format.sampleRate)
    }

    /// The start time of the loudest window of `length` seconds. Choruses are often the loudest part.
    /// The first `skip` part of the song is ignored, so a loud intro does not win.
    func loudestStart(length: Double, skip: Double = 0.1) -> Double {
        guard duration > length, !levels.isEmpty else { return 0 }
        let binsPerSecond = Double(levels.count) / duration
        let window = max(1, Int((length * binsPerSecond).rounded()))
        guard window < levels.count else { return 0 }
        let first = Int(Double(levels.count) * skip)
        let last = levels.count - window
        guard first <= last else { return 0 }

        var sum = levels[first..<(first + window)].reduce(0, +)
        var best = (index: first, sum: sum)
        if first < last {
            for i in (first + 1)...last {
                sum += levels[i + window - 1] - levels[i - 1]
                if sum > best.sum { best = (i, sum) }
            }
        }
        return (Double(best.index) / binsPerSecond).rounded()
    }
}
