import AVFoundation

/// Resamples mono Float32 audio to 16 kHz. Not thread-safe.
final class Resampler {

    // MARK: - Initializer
    init?(sourceRate: Double) {

        let output = Self.targetFormat
        guard let input = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sourceRate, channels: 1,
                                        interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { return nil }
        self.input = input
        self.converter = converter
        self.sourceRate = sourceRate
        self.output = output
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 Resampler")
        #endif
    }

    // MARK: - Private Properties
    private let input: AVAudioFormat
    private let output: AVAudioFormat
    private let converter: AVAudioConverter

    // MARK: - Public Properties
    let sourceRate: Double

    // MARK: - Public Methods
    /// Pass `end` once, after the last samples, to flush the filter.
    func convert(_ samples: [Float], end: Bool = false) -> [Float] {

        let capacity = AVAudioFrameCount(Double(samples.count) * self.output.sampleRate / self.sourceRate) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: self.output, frameCapacity: capacity) else { return [] }
        var buffer: AVAudioPCMBuffer?
        if !samples.isEmpty,
           let filled = AVAudioPCMBuffer(pcmFormat: self.input, frameCapacity: AVAudioFrameCount(samples.count)) {

            filled.frameLength = filled.frameCapacity
            samples.withUnsafeBufferPointer { filled.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
            buffer = filled
        }
        nonisolated(unsafe) var next = buffer
        var error: NSError?
        self.converter.convert(to: out, error: &error) { _, status in

            if let buffer = next {

                next = nil
                status.pointee = .haveData
                return buffer
            }
            status.pointee = end ? .endOfStream : .noDataNow
            return nil
        }
        return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
    }

    // MARK: - Private Methods
    private static var targetFormat: AVAudioFormat {

        AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    }
}

enum AudioSamples {

    /// Averages the first two channels of a Float32 buffer.
    static func mono(_ buffer: AVAudioPCMBuffer) -> [Float] {

        guard let channels = buffer.floatChannelData else { return [] }
        let count = Int(buffer.frameLength)
        let stride = buffer.stride
        if buffer.format.channelCount == 1 { return (0..<count).map { channels[0][$0 * stride] } }
        let second = buffer.format.isInterleaved ? channels[0] + 1 : channels[1]
        return (0..<count).map { (channels[0][$0 * stride] + second[$0 * stride]) / 2 }
    }
}
