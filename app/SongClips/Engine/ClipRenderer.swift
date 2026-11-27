import AVFoundation
import CoreGraphics
import CoreVideo

/// Writes a clip video: H.264 frames and the AAC audio of the clip, in an MP4 file (issue #19).
/// It replaces the Pillow frame and the ffmpeg video step of songclip.py.
enum ClipRenderer {
    struct Failed: LocalizedError {
        var reason: String
        var errorDescription: String? { "The video was not made: \(reason)" }
    }

    /// A CGImage for one frame. CGImage does not change after it is made, so it is safe to send
    /// to another task.
    struct Frame: @unchecked Sendable {
        var image: CGImage
    }

    /// The parts of a video: a still image, and the parts that move over it. CGImage does not
    /// change after it is made, so the scene is safe to send to another task.
    struct Scene: @unchecked Sendable {
        /// A record that turns. Rects are in pixels from the top left of the frame.
        struct Record {
            var disc: CGImage
            /// Light on the record that does not turn.
            var sheen: CGImage
            var rect: CGRect
            var secondsPerTurn: Double
        }

        /// A bar along the bottom that grows from the left while the clip plays.
        struct Bar {
            var rect: CGRect
            var color: CGColor
        }

        var still: CGImage
        var record: Record?
        var bar: Bar?
        /// The lyrics, drawn again in each frame (issue #26).
        var lyrics: LyricsLayer?

        init(still: CGImage, record: Record? = nil, bar: Bar? = nil, lyrics: LyricsLayer? = nil) {
            self.still = still
            self.record = record
            self.bar = bar
            self.lyrics = lyrics
        }

        /// True when all frames are the same.
        var isStill: Bool { record == nil && bar == nil && lyrics == nil }

        /// Draws the frame at `seconds` from the start. `part` is the part of the clip that played.
        func draw(in context: CGContext, seconds: Double, part: Double) {
            let width = CGFloat(still.width), height = CGFloat(still.height)
            context.draw(still, in: CGRect(x: 0, y: 0, width: width, height: height))
            if let record {
                // CGContext counts y from the bottom, and a positive angle turns to the left.
                let rect = CGRect(x: record.rect.minX, y: height - record.rect.maxY, width: record.rect.width, height: record.rect.height)
                context.saveGState()
                context.interpolationQuality = .high
                context.translateBy(x: rect.midX, y: rect.midY)
                context.rotate(by: -seconds / record.secondsPerTurn * 2 * .pi)
                context.draw(record.disc, in: CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height))
                context.restoreGState()
                context.draw(record.sheen, in: rect)
            }
            if let bar {
                context.setFillColor(bar.color)
                context.fill(CGRect(x: bar.rect.minX, y: height - bar.rect.maxY,
                                    width: bar.rect.width * min(max(part, 0), 1), height: bar.rect.height))
            }
            lyrics?.draw(in: context, at: seconds, frameHeight: height)
        }
    }

    static let framesPerSecond: Int32 = 30

    /// Writes `output` from one still frame and the audio file. The video is as long as the audio.
    /// Returns the length in seconds.
    static func render(still frame: Frame, audio: URL, to output: URL,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Double {
        try await render(Scene(still: frame.image), audio: audio, to: output, progress: progress)
    }

    /// Writes `output` from the scene and the audio file. The video is as long as the audio.
    /// Returns the length in seconds.
    static func render(_ scene: Scene, audio: URL, to output: URL,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Double {
        let width = scene.still.width, height = scene.still.height
        let asset = AVURLAsset(url: audio)
        let duration = try await asset.load(.duration)
        guard duration.seconds > 0, let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Failed(reason: "the audio file has no sound.")
        }
        let audioFormat = try await audioTrack.load(.formatDescriptions).first

        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        // The index goes at the start of the file, as with "-movflags +faststart".
        writer.shouldOptimizeForNetworkUse = true

        let video = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings(width: width, height: height))
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        // The audio is AAC already, so it goes into the file without a new encode.
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: audioFormat)
        sound.expectsMediaDataInRealTime = false
        guard writer.canAdd(video), writer.canAdd(sound) else { throw Failed(reason: "the MP4 writer refused a track.") }
        writer.add(video)
        writer.add(sound)

        let reader = try AVAssetReader(asset: asset)
        let samples = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
        reader.add(samples)

        // A still video uses one buffer for all frames.
        let stillPixels = scene.isStill ? try pixelBuffer(from: scene.still) : nil
        let frameCount = Int((duration.seconds * Double(framesPerSecond)).rounded(.up))

        guard writer.startWriting() else { throw Failed(reason: writer.error?.localizedDescription ?? "the writer did not start.") }
        guard reader.startReading() else { throw Failed(reason: reader.error?.localizedDescription ?? "the audio was not readable.") }
        writer.startSession(atSourceTime: .zero)

        #if DEBUG
        // Test hook: -SCRenderFrameDelay 50 waits 50 ms after each frame, so a capture can show a running render.
        let frameDelay = UserDefaults.standard.integer(forKey: "SCRenderFrameDelay")
        #endif
        // The writer wants video and audio in turns, so one loop feeds both inputs.
        var nextFrame = 0
        var audioDone = false
        while nextFrame < frameCount || !audioDone {
            if Task.isCancelled {
                reader.cancelReading()
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: output)
                throw CancellationError()
            }
            var wrote = false
            if nextFrame < frameCount && video.isReadyForMoreMediaData {
                let time = CMTime(value: CMTimeValue(nextFrame), timescale: framesPerSecond)
                let pixels = try stillPixels ?? movingFrame(scene, at: time.seconds, of: duration.seconds, pool: adaptor.pixelBufferPool)
                guard adaptor.append(pixels, withPresentationTime: time) else {
                    throw Failed(reason: writer.error?.localizedDescription ?? "a frame was not written.")
                }
                nextFrame += 1
                wrote = true
                if nextFrame % Int(framesPerSecond) == 0 || nextFrame == frameCount {
                    progress(Double(nextFrame) / Double(frameCount))
                }
                if nextFrame == frameCount { video.markAsFinished() }
                #if DEBUG
                if frameDelay > 0 { try? await Task.sleep(for: .milliseconds(frameDelay)) }
                #endif
            }
            if !audioDone && sound.isReadyForMoreMediaData {
                if let buffer = samples.copyNextSampleBuffer() {
                    guard sound.append(buffer) else {
                        throw Failed(reason: writer.error?.localizedDescription ?? "the audio was not written.")
                    }
                } else {
                    sound.markAsFinished()
                    audioDone = true
                }
                wrote = true
            }
            if !wrote { try await Task.sleep(for: .milliseconds(2)) }
        }

        // The video track ends with the audio.
        writer.endSession(atSourceTime: duration)
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw Failed(reason: writer.error?.localizedDescription ?? "the writer did not finish.")
        }
        return duration.seconds
    }

    /// H.264 High profile, BT.709 colors. A still picture needs few bits, so the frames stay sharp.
    static func videoSettings(width: Int, height: Int) -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 6_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: Int(framesPerSecond),
                AVVideoMaxKeyFrameIntervalKey: Int(framesPerSecond) * 2,
            ],
        ]
    }

    /// The image in a BGRA pixel buffer, in sRGB.
    static func pixelBuffer(from image: CGImage) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ] as CFDictionary
        guard CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, attributes, &buffer) == kCVReturnSuccess,
              let buffer else { throw Failed(reason: "no memory for a frame.") }
        try draw(into: buffer) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return buffer
    }

    /// One frame of a scene with moving parts, in a buffer from the pool of the writer.
    static func movingFrame(_ scene: Scene, at seconds: Double, of duration: Double, pool: CVPixelBufferPool?) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
            throw Failed(reason: "no memory for a frame.")
        }
        try draw(into: buffer) { scene.draw(in: $0, seconds: seconds, part: seconds / max(duration, 0.001)) }
        return buffer
    }

    /// Draws into a BGRA buffer with a CGContext in sRGB.
    private static func draw(into buffer: CVPixelBuffer, _ body: (CGContext) -> Void) throws {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw Failed(reason: "the frame could not be drawn.") }
        body(context)
        CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
    }
}
