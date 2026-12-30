import Foundation

public enum LiveUpdate: Sendable, Equatable {

    /// Meter value, 0...1.
    case level(Float)
    case transcript(TranscriptSnapshot)
}

/// What the UI needs: microphone dictation and file transcription.
@MainActor
public final class TranscriptionService {

    // MARK: - Types
    private struct Recording {

        let id: SessionID
        let pump: Task<Void, Never>
        let updates: AsyncThrowingStream<LiveUpdate, Error>.Continuation
    }

    // MARK: - Dependency
    private let capture: AudioCaptureManager

    // MARK: - Initializer
    public init(engine: TinyASREngine = TinyASREngine(), capture: AudioCaptureManager = AudioCaptureManager()) {

        self.engine = engine
        self.capture = capture
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 TranscriptionService")
        #endif
    }

    // MARK: - Private Properties
    private var recording: Task<Recording, Error>?

    // MARK: - Public Properties
    public let engine: TinyASREngine
    public var isRecording: Bool { self.recording != nil }

    // MARK: - Public Methods

    /// Starts dictating. The stream ends after `stopLive` / `cancelLive`, or with an error (then call `stopLive`
    /// to get the text recognized until then).
    public func startLive(_ mode: LanguageMode) async throws -> AsyncThrowingStream<LiveUpdate, Error> {

        guard self.recording == nil else { throw AudioCaptureError.alreadyRunning }
        let (stream, updates) = AsyncThrowingStream<LiveUpdate, Error>.makeStream()
        let chunks = try self.capture.start { updates.yield(.level($0)) }
        let start = Task { [engine = self.engine, capture = self.capture] in

            do {

                let id = try await engine.startSession(mode)
                let pump = Task.detached(priority: .userInitiated) {

                    do {

                        for try await chunk in chunks {

                            updates.yield(.transcript(try await engine.push(chunk, to: id)))
                        }
                    } catch {

                        capture.stop()
                        updates.finish(throwing: error)
                    }
                }
                return Recording(id: id, pump: pump, updates: updates)
            } catch {

                capture.stop()
                updates.finish(throwing: error)
                throw error
            }
        }
        self.recording = start
        do {

            _ = try await start.value
        } catch {

            if self.recording == start { self.recording = nil }
            throw error
        }
        return stream
    }

    /// Stops the microphone and returns the final text.
    public func stopLive() async throws -> TranscriptSnapshot {

        guard let start = self.recording else { throw TinyASRError.unknownSession }
        self.recording = nil
        self.capture.stop()
        let live = try await start.value
        await live.pump.value
        defer { live.updates.finish() }
        let result = try await self.engine.finish(live.id)
        live.updates.yield(.transcript(result))
        return result
    }

    /// Stops and throws the recording away.
    public func cancelLive() async {

        guard let start = self.recording else { return }
        self.recording = nil
        self.capture.stop()
        guard let live = try? await start.value else { return }
        live.pump.cancel()
        await live.pump.value
        await self.engine.cancel(live.id)
        live.updates.finish()
    }

    public func transcribe(file: URL, mode: LanguageMode) -> AsyncThrowingStream<FileTranscriptionUpdate, Error> {

        self.engine.transcribeFile(file, mode: mode)
    }
}
