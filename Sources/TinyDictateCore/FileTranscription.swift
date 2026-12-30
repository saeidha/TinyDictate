import Foundation

public struct FileTranscriptionUpdate: Sendable, Equatable {

    /// All text recognized so far.
    public let text: String
    /// 0...1.
    public let progress: Double
    /// Nil while auto mode is still reading the first minute.
    public let language: SpeechLanguage?
    public let isFinal: Bool
}

extension TinyASREngine {

    /// Transcribes an audio or video file in constant memory. Cancel the consuming task to stop.
    /// Intermediate updates may be skipped by a slow consumer; the final one never is.
    public nonisolated func transcribeFile(_ url: URL, mode: LanguageMode)
        -> AsyncThrowingStream<FileTranscriptionUpdate, Error> {

        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in

            let task = Task.detached(priority: .userInitiated) {

                do {

                    try await self.run(url, mode: mode) { continuation.yield($0) }
                    continuation.finish()
                } catch {

                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private nonisolated func run(_ url: URL, mode: LanguageMode,
                                 report: @Sendable (FileTranscriptionUpdate) -> Void) async throws {

        var job: FileID?
        var held: [Float] = []
        var progress = 0.0

        func start() async throws -> FileID {

            var language = mode.fixed
            if language == nil { language = try await self.detectLanguage(held)?.language ?? .english }
            let id = try await self.openFile(language ?? .english)
            job = id
            return id
        }

        func feed(_ id: FileID, _ samples: [Float], duration: Double) async throws {

            let (snapshot, position) = try await self.feedFile(id, samples)
            progress = max(progress, duration > 0 ? min(0.99, position / duration) : 0)
            report(FileTranscriptionUpdate(text: snapshot.text, progress: progress, language: snapshot.language,
                                           isFinal: false))
        }

        do {

            var duration = 0.0
            for try await chunk in AudioFileDecoder.decode(url) {

                try Task.checkCancellation()
                duration = chunk.duration
                if let job {

                    try await feed(job, chunk.samples, duration: duration)
                    continue
                }
                held += chunk.samples
                if mode.fixed == nil && held.count < 60 * 16_000 {

                    report(FileTranscriptionUpdate(text: "", progress: 0, language: nil, isFinal: false))
                    continue
                }
                let id = try await start()
                try await feed(id, held, duration: duration)
                held = []
            }
            try Task.checkCancellation()
            let id: FileID
            if let job {

                id = job
            } else {

                id = try await start()
                try await feed(id, held, duration: duration)
            }
            let snapshot = try await self.finishFile(id)
            report(FileTranscriptionUpdate(text: snapshot.text, progress: 1, language: snapshot.language, isFinal: true))
            await self.closeFile(id)
        } catch {

            if let job { await self.closeFile(job) }
            throw error
        }
    }
}
