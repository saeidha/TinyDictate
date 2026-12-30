import Foundation

public enum LiveUpdate: Sendable, Equatable {
    /// Meter value, 0...1.
    case level(Float)
    case transcript(TranscriptSnapshot)
}

/// What the UI needs: microphone dictation and file transcription.
@MainActor
public final class TranscriptionService {
    public let engine: TinyASREngine
    private let capture = AudioCaptureManager()

    private struct Recording {
        let id: SessionID
        let pump: Task<Void, Never>
        let updates: AsyncThrowingStream<LiveUpdate, Error>.Continuation
    }
    private var recording: Task<Recording, Error>?

    public init(engine: TinyASREngine = TinyASREngine()) {
        self.engine = engine
    }

    public var isRecording: Bool { recording != nil }

    /// Starts dictating. The stream ends after `stopLive` / `cancelLive`, or with an error (then call `stopLive`
    /// to get the text recognized until then).
    public func startLive(_ mode: LanguageMode) async throws -> AsyncThrowingStream<LiveUpdate, Error> {
        guard recording == nil else { throw AudioCaptureError.alreadyRunning }
        let (stream, updates) = AsyncThrowingStream<LiveUpdate, Error>.makeStream()
        // Record first, so that nothing is lost while the models load.
        let chunks = try capture.start { updates.yield(.level($0)) }
        let start = Task { [engine, capture] in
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
        recording = start
        do {
            _ = try await start.value
        } catch {
            if recording == start { recording = nil }
            throw error
        }
        return stream
    }

    /// Stops the microphone and returns the final text.
    public func stopLive() async throws -> TranscriptSnapshot {
        guard let start = recording else { throw TinyASRError.unknownSession }
        recording = nil
        capture.stop()
        let live = try await start.value
        await live.pump.value
        defer { live.updates.finish() }
        let result = try await engine.finish(live.id)
        live.updates.yield(.transcript(result))
        return result
    }

    /// Stops and throws the recording away.
    public func cancelLive() async {
        guard let start = recording else { return }
        recording = nil
        capture.stop()
        guard let live = try? await start.value else { return }
        live.pump.cancel()
        await live.pump.value
        await engine.cancel(live.id)
        live.updates.finish()
    }

    public func transcribe(file: URL, mode: LanguageMode) -> AsyncThrowingStream<FileTranscriptionUpdate, Error> {
        engine.transcribeFile(file, mode: mode)
    }
}
