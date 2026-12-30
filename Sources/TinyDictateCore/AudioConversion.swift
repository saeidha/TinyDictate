import AVFoundation

/// Resamples mono Float32 audio to 16 kHz. Not thread-safe.
final class Resampler {
    private let input: AVAudioFormat
    private let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1,
                                       interleaved: false)!
    private let converter: AVAudioConverter
    let sourceRate: Double

    init?(sourceRate: Double) {
        guard let input = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sourceRate, channels: 1,
                                        interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { return nil }
        self.input = input
        self.converter = converter
        self.sourceRate = sourceRate
    }

    /// Pass `end` once, after the last samples, to flush the filter.
    func convert(_ samples: [Float], end: Bool = false) -> [Float] {
        let capacity = AVAudioFrameCount(Double(samples.count) * output.sampleRate / sourceRate) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return [] }
        var buffer: AVAudioPCMBuffer?
        if !samples.isEmpty, let filled = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(samples.count)) {
            filled.frameLength = filled.frameCapacity
            samples.withUnsafeBufferPointer { filled.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
            buffer = filled
        }
        // The input block runs synchronously, inside convert.
        nonisolated(unsafe) var next = buffer
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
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
}

/// Averages the first two channels of a Float32 buffer.
func monoSamples(_ buffer: AVAudioPCMBuffer) -> [Float] {
    guard let channels = buffer.floatChannelData else { return [] }
    let count = Int(buffer.frameLength)
    let stride = buffer.stride
    if buffer.format.channelCount == 1 { return (0..<count).map { channels[0][$0 * stride] } }
    // Interleaved buffers have a single pointer.
    let second = buffer.format.isInterleaved ? channels[0] + 1 : channels[1]
    return (0..<count).map { (channels[0][$0 * stride] + second[$0 * stride]) / 2 }
}
