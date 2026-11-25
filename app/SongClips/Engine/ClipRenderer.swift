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

    static let framesPerSecond: Int32 = 30

    /// Writes `output` from one still frame and the audio file. The video is as long as the audio.
    /// Returns the length in seconds.
    static func render(still frame: Frame, audio: URL, to output: URL,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Double {
        let width = frame.image.width, height = frame.image.height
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

        let pixels = try pixelBuffer(from: frame.image)
        let frameCount = Int((duration.seconds * Double(framesPerSecond)).rounded(.up))

        guard writer.startWriting() else { throw Failed(reason: writer.error?.localizedDescription ?? "the writer did not start.") }
        guard reader.startReading() else { throw Failed(reason: reader.error?.localizedDescription ?? "the audio was not readable.") }
        writer.startSession(atSourceTime: .zero)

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
                guard adaptor.append(pixels, withPresentationTime: time) else {
                    throw Failed(reason: writer.error?.localizedDescription ?? "a frame was not written.")
                }
                nextFrame += 1
                wrote = true
                if nextFrame % Int(framesPerSecond) == 0 || nextFrame == frameCount {
                    progress(Double(nextFrame) / Double(frameCount))
                }
                if nextFrame == frameCount { video.markAsFinished() }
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
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw Failed(reason: "the frame could not be drawn.") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
        return buffer
    }
}
