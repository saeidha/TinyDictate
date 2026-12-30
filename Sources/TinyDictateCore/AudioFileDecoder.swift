import AVFoundation

public struct DecodedChunk: Sendable {
    /// 16 kHz mono Float32.
    public let samples: [Float]
    /// Length of the whole file in seconds (0 if unknown).
    public let duration: Double
    /// Fraction of the file decoded, 0...1.
    public let progress: Double
}

public enum AudioDecodingError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedFormat(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let name): "\(name) is not an audio format this Mac can read."
        case .failed(let reason): "Could not read the audio: \(reason)"
        }
    }
}

public enum AudioFileDecoder {
    /// Decodes on demand: nothing is read until the consumer asks for the next chunk.
    public static func decode(_ url: URL, chunkSeconds: Double = 5) -> AsyncThrowingStream<DecodedChunk, Error> {
        let source = Source(url: url, chunk: max(1, Int(chunkSeconds * 16_000)))
        return AsyncThrowingStream(unfolding: { try await source.next() })
    }
}

/// Used by one consumer at a time, as `unfolding` calls are sequential.
private final class Source: @unchecked Sendable {
    private enum Backend {
        case asset(AVAssetReader, AVAssetReaderTrackOutput)
        case file(AVAudioFile, Resampler)
    }

    private let url: URL
    private let chunk: Int
    private var backend: Backend?
    private var duration = 0.0
    private var delivered = 0
    private var buffered: [Float] = []
    private var ended = false

    init(url: URL, chunk: Int) {
        self.url = url
        self.chunk = chunk
    }

    func next() async throws -> DecodedChunk? {
        try Task.checkCancellation()
        if backend == nil { try await open() }
        while !ended && buffered.count < chunk { try read() }
        guard !buffered.isEmpty else { return nil }
        let count = min(chunk, buffered.count)
        // Downmixing can overshoot; the recognizer expects -1...1.
        let samples = buffered.prefix(count).map { min(1, max(-1, $0)) }
        buffered.removeFirst(count)
        delivered += count
        let done = ended && buffered.isEmpty
        let fraction = duration > 0 ? min(1, Double(delivered) / 16_000 / duration) : 0
        return DecodedChunk(samples: samples, duration: duration, progress: done ? 1 : fraction)
    }

    private func open() async throws {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw AudioDecodingError.failed("\(url.lastPathComponent) cannot be opened")
        }
        // AVAssetReader also takes the sound of video files; AVAudioFile reads some formats it does not (Ogg).
        let asset = AVURLAsset(url: url)
        if let track = try? await asset.loadTracks(withMediaType: .audio).first,
           let reader = try? AVAssetReader(asset: asset) {
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
                AVLinearPCMIsBigEndianKey: false,
            ])
            if reader.canAdd(output) {
                reader.add(output)
                if reader.startReading() {
                    duration = (try? await asset.load(.duration).seconds) ?? 0
                    backend = .asset(reader, output)
                    return
                }
            }
        }
        guard let file = try? AVAudioFile(forReading: url),
              let resampler = Resampler(sourceRate: file.processingFormat.sampleRate) else {
            throw AudioDecodingError.unsupportedFormat(url.lastPathComponent)
        }
        duration = Double(file.length) / file.processingFormat.sampleRate
        backend = .file(file, resampler)
    }

    private func read() throws {
        switch backend {
        case .asset(let reader, let output):
            guard let sample = output.copyNextSampleBuffer() else {
                if reader.status == .failed {
                    throw AudioDecodingError.failed(reader.error?.localizedDescription ?? "decoder error")
                }
                ended = true
                return
            }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
            let bytes = CMBlockBufferGetDataLength(block)
            var samples = [Float](repeating: 0, count: bytes / MemoryLayout<Float>.size)
            let status = samples.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            guard status == noErr else { throw AudioDecodingError.failed("cannot read samples (\(status))") }
            buffered += samples
        case .file(let file, let resampler):
            guard file.framePosition < file.length,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32_768) else {
                buffered += resampler.convert([], end: true)
                ended = true
                return
            }
            do {
                try file.read(into: buffer)
            } catch {
                throw AudioDecodingError.failed(error.localizedDescription)
            }
            if buffer.frameLength == 0 {
                buffered += resampler.convert([], end: true)
                ended = true
            } else {
                buffered += resampler.convert(monoSamples(buffer))
            }
        case nil:
            ended = true
        }
    }
}
