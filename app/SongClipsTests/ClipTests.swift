import AVFoundation
import Foundation
import Testing
@testable import SongClips

@Suite("Clip screen helpers")
struct ClipHelperTests {
    /// Writes a test tone: quiet, then loud from `loudFrom` to `loudTo` seconds, then quiet.
    private func makeTone(seconds: Double, loudFrom: Double, loudTo: Double, ext: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "tone-\(UUID().uuidString).\(ext)")
        let rate = 44_100.0
        let settings: [String: Any] = ext == "m4a"
            ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2]
            : [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
               AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(seconds * rate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for c in 0..<Int(format.channelCount) {
            let data = buffer.floatChannelData![c]
            for i in 0..<Int(frames) {
                let t = Double(i) / rate
                let amp: Float = (t >= loudFrom && t < loudTo) ? 0.8 : 0.05
                data[i] = amp * Float(sin(2 * .pi * 440 * t))
            }
        }
        try file.write(from: buffer)
        return url
    }

    @Test(arguments: ["caf", "m4a"])
    func waveformFindsTheLoudPart(ext: String) async throws {
        let url = try makeTone(seconds: 20, loudFrom: 12, loudTo: 17, ext: ext)
        defer { try? FileManager.default.removeItem(at: url) }
        let waveform = try await Waveform.load(from: url, bins: 200)
        #expect(abs(waveform.duration - 20) < 0.2)
        #expect(waveform.levels.count >= 195 && waveform.levels.count <= 205)
        #expect(waveform.levels.max() == 1)
        #expect(abs(waveform.loudestStart(length: 5, skip: 0) - 12) <= 1)
    }

    @Test func loudestStartSkipsTheIntro() {
        // 100 s, one bin per second: loud intro (0-10 s) and a louder-on-average chorus (60-75 s).
        var levels = [Float](repeating: 0.2, count: 100)
        for i in 0..<10 { levels[i] = 1 }
        for i in 60..<75 { levels[i] = 0.9 }
        let waveform = Waveform(levels: levels, duration: 100)
        #expect(waveform.loudestStart(length: 15) == 60)
        #expect(waveform.loudestStart(length: 15, skip: 0) == 60)   // the chorus is longer, so it still wins
        #expect(waveform.loudestStart(length: 200) == 0)            // window longer than the song
    }

    @Test func parsesDownloadProgress() {
        #expect(AudioCache.downloadProgress(in: "[download]  42.3% of    5.12MiB at  1.20MiB/s ETA 00:03") == 0.423)
        #expect(AudioCache.downloadProgress(in: "[download] 100% of 5.12MiB in 00:00:04") == 1)
        #expect(AudioCache.downloadProgress(in: "[youtube] abc: Downloading webpage") == nil)
    }

    @Test func cachePathIsSafe() {
        #expect(AudioCache.libraryPath(forVideo: "V_Ydoe4Q-Gg") == "cache/audio/V_Ydoe4Q-Gg.m4a")
        #expect(AudioCache.libraryPath(forVideo: "../x/y") == "cache/audio/___x_y.m4a")
    }

    @Test func formatsTenths() {
        #expect(formatTenths(101.5) == "1:41.5")
        #expect(formatTenths(59.96) == "1:00.0")
        #expect(formatTenths(-3) == "0:00.0")
    }
}
