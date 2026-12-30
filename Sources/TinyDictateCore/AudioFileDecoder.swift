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

    // MARK: - Types
    private enum Backend {

        case asset(AVAssetReader, AVAssetReaderTrackOutput)
        case file(AVAudioFile, Resampler)
    }

    // MARK: - Initializer
    init(url: URL, chunk: Int) {

        self.url = url
        self.chunk = chunk
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 AudioFileDecoder")
        #endif
    }

    // MARK: - Private Properties
    private let url: URL
    private let chunk: Int
    private var backend: Backend?
    private var duration = 0.0
    private var delivered = 0
    private var buffered: [Float] = []
    private var didEnd = false

    // MARK: - Public Methods
    func next() async throws -> DecodedChunk? {

        try Task.checkCancellation()
        if self.backend == nil { try await self.open() }
        while !self.didEnd && self.buffered.count < self.chunk { try self.read() }
        guard !self.buffered.isEmpty else { return nil }
        let count = min(self.chunk, self.buffered.count)
        let samples = self.buffered.prefix(count).map { min(1, max(-1, $0)) }
        self.buffered.removeFirst(count)
        self.delivered += count
        let done = self.didEnd && self.buffered.isEmpty
        let fraction = self.duration > 0 ? min(1, Double(self.delivered) / 16_000 / self.duration) : 0
        return DecodedChunk(samples: samples, duration: self.duration, progress: done ? 1 : fraction)
    }

    // MARK: - Private Methods
    private func open() async throws {

        guard FileManager.default.isReadableFile(atPath: self.url.path) else {

            throw AudioDecodingError.failed("\(self.url.lastPathComponent) cannot be opened")
        }
        let asset = AVURLAsset(url: self.url)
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

                    self.duration = (try? await asset.load(.duration).seconds) ?? 0
                    self.backend = .asset(reader, output)
                    return
                }
            }
        }
        guard let file = try? AVAudioFile(forReading: self.url),
              let resampler = Resampler(sourceRate: file.processingFormat.sampleRate) else {

            throw AudioDecodingError.unsupportedFormat(self.url.lastPathComponent)
        }
        self.duration = Double(file.length) / file.processingFormat.sampleRate
        self.backend = .file(file, resampler)
    }

    private func read() throws {

        switch self.backend {

        case .asset(let reader, let output):
            guard let sample = output.copyNextSampleBuffer() else {

                if reader.status == .failed {

                    throw AudioDecodingError.failed(reader.error?.localizedDescription ?? "decoder error")
                }
                self.didEnd = true
                return
            }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
            let bytes = CMBlockBufferGetDataLength(block)
            var samples = [Float](repeating: 0, count: bytes / MemoryLayout<Float>.size)
            let status = samples.withUnsafeMutableBytes {

                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            guard status == noErr else { throw AudioDecodingError.failed("cannot read samples (\(status))") }
            self.buffered += samples

        case .file(let file, let resampler):
            guard file.framePosition < file.length,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32_768) else {

                self.buffered += resampler.convert([], end: true)
                self.didEnd = true
                return
            }
            do {

                try file.read(into: buffer)
            } catch {

                throw AudioDecodingError.failed(error.localizedDescription)
            }
            if buffer.frameLength == 0 {

                self.buffered += resampler.convert([], end: true)
                self.didEnd = true
            } else {

                self.buffered += resampler.convert(AudioSamples.mono(buffer))
            }

        case nil:
            self.didEnd = true
        }
    }
}
