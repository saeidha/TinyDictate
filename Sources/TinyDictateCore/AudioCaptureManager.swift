import AVFoundation

public enum MicrophonePermission: Sendable { case undetermined, granted, denied }

public enum AudioCaptureError: Error, Sendable, Equatable, LocalizedError {
    case permissionDenied
    case noInputDevice
    case alreadyRunning
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied: "Microphone access is turned off for TinyDictate."
        case .noInputDevice: "No microphone was found."
        case .alreadyRunning: "A recording is already running."
        case .failed(let reason): "Recording failed: \(reason)"
        }
    }
}

/// Records the default input as 16 kHz mono Float32.
public final class AudioCaptureManager: @unchecked Sendable {
    public typealias Chunks = AsyncThrowingStream<[Float], Error>

    // Everything mutable is confined to `queue`.
    private let queue = DispatchQueue(label: "TinyDictate.capture", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var resampler: Resampler?
    private var chunks: Chunks.Continuation?
    private var level: (@Sendable (Float) -> Void)?
    private var observer: (any NSObjectProtocol)?
    private var generation = 0

    public init() {}

    public static var permission: MicrophonePermission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .undetermined
        default: .denied
        }
    }

    public static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Starts recording. `onLevel` gets a meter value (0...1) for each block, on a background queue.
    public func start(onLevel: (@Sendable (Float) -> Void)? = nil) throws -> Chunks {
        guard Self.permission == .granted else { throw AudioCaptureError.permissionDenied }
        return try queue.sync {
            guard chunks == nil else { throw AudioCaptureError.alreadyRunning }
            let (stream, continuation) = Chunks.makeStream()
            chunks = continuation
            level = onLevel
            do {
                try startEngine()
            } catch {
                tearDown()
                chunks = nil
                throw error
            }
            return stream
        }
    }

    /// Stops recording; the stream delivers what was captured and ends.
    public func stop() {
        queue.sync { end(throwing: nil) }
    }

    private func startEngine() throws {
        guard AVCaptureDevice.default(for: .audio) != nil else { throw AudioCaptureError.noInputDevice }
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioCaptureError.noInputDevice }
        generation += 1
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil, block: tap(generation))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw AudioCaptureError.failed(error.localizedDescription)
        }
        self.engine = engine
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.restart() }
        }
    }

    /// The tap only copies; conversion happens on `queue`.
    private func tap(_ generation: Int) -> AVAudioNodeTapBlock {
        { [weak self] buffer, _ in
            let samples = monoSamples(buffer)
            let rate = buffer.format.sampleRate
            guard let self else { return }
            self.queue.async { self.process(samples, rate: rate, generation: generation) }
        }
    }

    private func process(_ samples: [Float], rate: Double, generation: Int) {
        guard generation == self.generation, let chunks, !samples.isEmpty else { return }
        if resampler?.sourceRate != rate { resampler = Resampler(sourceRate: rate) }
        guard let out = resampler?.convert(samples), !out.isEmpty else { return }
        level?(Self.meter(out))
        chunks.yield(out)
    }

    /// -50 dBFS and below is 0, full scale is 1.
    static func meter(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        return min(1, max(0, (10 * log10(max(power, 1e-10)) + 50) / 50))
    }

    /// The input device changed: carry on with the new one, or end with an error.
    private func restart() {
        guard chunks != nil else { return }
        tearDown()
        do {
            try startEngine()
        } catch {
            end(throwing: error)
        }
    }

    private func tearDown() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func end(throwing error: (any Error)?) {
        guard chunks != nil else { return }
        tearDown()
        // Blocks already queued by the tap run first, then this flush.
        let generation = generation
        queue.async { [self] in
            guard generation == self.generation, let chunks else { return }
            if let tail = resampler?.convert([], end: true), !tail.isEmpty { chunks.yield(tail) }
            chunks.finish(throwing: error)
            self.chunks = nil
            resampler = nil
            level = nil
        }
    }
}
