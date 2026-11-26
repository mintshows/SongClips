import AVFoundation

/// Cuts a part of a song into an AAC file, with fades. It uses AVFoundation, so the app does
/// not need ffmpeg (#28). The fades are linear, as the `afade` filter of ffmpeg in songclip.py.
enum AudioClip {
    /// The AAC bit rate of the clip, as in songclip.py.
    static let bitRate = 256_000

    /// Writes `length` seconds from `start` of `file` to `output`. The clip is shorter when the
    /// song ends first. The sample rate and the channels stay as in the song.
    static func cut(_ file: URL, start: Double, length: Double, fadeIn: Double, fadeOut: Double, to output: URL) throws {
        let input: AVAudioFile
        do {
            input = try AVAudioFile(forReading: file)
        } catch {
            throw EngineError(message: "The app cannot read the audio of this video. Choose another audio source.")
        }
        let format = input.processingFormat
        let rate = format.sampleRate
        let first = AVAudioFramePosition((max(0, start) * rate).rounded())
        guard first < input.length else {
            throw EngineError(message: "The start of the clip is after the end of the song.")
        }
        let total = AVAudioFrameCount(min(Double(input.length - first), (length * rate).rounded()))
        input.framePosition = first

        try? FileManager.default.removeItem(at: output)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitRateKey: format.channelCount > 1 ? bitRate : bitRate / 2,
        ]
        let writer = try AVAudioFile(forWriting: output, settings: settings,
                                     commonFormat: .pcmFormatFloat32, interleaved: false)
        defer { writer.close() }

        let chunk: AVAudioFrameCount = 32_768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw EngineError(message: "The audio cut failed: no memory for the audio.")
        }
        let fadeInFrames = fadeIn * rate, fadeOutFrames = fadeOut * rate, end = Double(total)
        var done: AVAudioFrameCount = 0
        while done < total {
            try input.read(into: buffer, frameCount: min(chunk, total - done))
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            for frame in 0..<Int(buffer.frameLength) {
                let gain = Float(Self.gain(at: Double(done) + Double(frame), end: end,
                                           fadeIn: fadeInFrames, fadeOut: fadeOutFrames))
                guard gain < 1 else { continue }
                for channel in 0..<Int(format.channelCount) { channels[channel][frame] *= gain }
            }
            try writer.write(from: buffer)
            done += buffer.frameLength
        }
    }

    /// The volume (0 to 1) at a frame of the clip. `end`, `fadeIn` and `fadeOut` are in frames.
    static func gain(at frame: Double, end: Double, fadeIn: Double, fadeOut: Double) -> Double {
        var gain = 1.0
        if fadeIn > 0 && frame < fadeIn { gain = frame / fadeIn }
        if fadeOut > 0 && frame > end - fadeOut { gain = min(gain, max(0, (end - frame) / fadeOut)) }
        return gain
    }
}
