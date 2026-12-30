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

    // MARK: - Types
    public typealias Chunks = AsyncThrowingStream<[Float], Error>

    // MARK: - Initializer
    public init() {}

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 AudioCaptureManager")
        #endif
    }

    // MARK: - Private Properties
    private let queue = DispatchQueue(label: "TinyDictate.capture", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var resampler: Resampler?
    private var chunks: Chunks.Continuation?
    private var level: (@Sendable (Float) -> Void)?
    private var observer: (any NSObjectProtocol)?
    private var generation = 0

    // MARK: - Public Properties
    public static var permission: MicrophonePermission {

        switch AVCaptureDevice.authorizationStatus(for: .audio) {

        case .authorized: .granted

        case .notDetermined: .undetermined

        default: .denied
        }
    }

    // MARK: - Public Methods
    public static func requestPermission() async -> Bool {

        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Starts recording. `onLevel` gets a meter value (0...1) for each block, on a background queue.
    public func start(onLevel: (@Sendable (Float) -> Void)? = nil) throws -> Chunks {

        guard Self.permission == .granted else { throw AudioCaptureError.permissionDenied }
        return try self.queue.sync {

            guard self.chunks == nil else { throw AudioCaptureError.alreadyRunning }
            let (stream, continuation) = Chunks.makeStream()
            self.chunks = continuation
            self.level = onLevel
            do {

                try self.startEngine()
            } catch {

                self.tearDown()
                self.chunks = nil
                throw error
            }
            return stream
        }
    }

    /// Stops recording; the stream delivers what was captured and ends.
    public func stop() {

        self.queue.sync { self.end(throwing: nil) }
    }

    static func meter(_ samples: [Float]) -> Float {

        guard !samples.isEmpty else { return 0 }
        let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        return min(1, max(0, (10 * log10(max(power, 1e-10)) + 50) / 50))
    }

    // MARK: - Private Methods
    private func startEngine() throws {

        guard AVCaptureDevice.default(for: .audio) != nil else { throw AudioCaptureError.noInputDevice }
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioCaptureError.noInputDevice }
        self.generation += 1
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil, block: self.tap(self.generation))
        engine.prepare()
        do {

            try engine.start()
        } catch {

            engine.inputNode.removeTap(onBus: 0)
            throw AudioCaptureError.failed(error.localizedDescription)
        }
        self.engine = engine
        self.observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in

            guard let self else { return }
            self.queue.async { self.restart() }
        }
    }

    private func tap(_ generation: Int) -> AVAudioNodeTapBlock {

        { [weak self] buffer, _ in

            guard let self else { return }
            let samples = AudioSamples.mono(buffer)
            let rate = buffer.format.sampleRate
            self.queue.async { self.process(samples, rate: rate, generation: generation) }
        }
    }

    private func process(_ samples: [Float], rate: Double, generation: Int) {

        guard generation == self.generation, let chunks = self.chunks, !samples.isEmpty else { return }
        if self.resampler?.sourceRate != rate { self.resampler = Resampler(sourceRate: rate) }
        guard let out = self.resampler?.convert(samples), !out.isEmpty else { return }
        self.level?(Self.meter(out))
        chunks.yield(out)
    }

    private func restart() {

        guard self.chunks != nil else { return }
        self.tearDown()
        do {

            try self.startEngine()
        } catch {

            self.end(throwing: error)
        }
    }

    private func tearDown() {

        if let observer = self.observer { NotificationCenter.default.removeObserver(observer) }
        self.observer = nil
        self.engine?.inputNode.removeTap(onBus: 0)
        self.engine?.stop()
        self.engine = nil
    }

    private func end(throwing error: (any Error)?) {

        guard self.chunks != nil else { return }
        self.tearDown()
        let generation = self.generation
        self.queue.async { [self] in

            guard generation == self.generation, let chunks = self.chunks else { return }
            if let tail = self.resampler?.convert([], end: true), !tail.isEmpty { chunks.yield(tail) }
            chunks.finish(throwing: error)
            self.chunks = nil
            self.resampler = nil
            self.level = nil
        }
    }
}
