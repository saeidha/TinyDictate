import CTinyASR
import Foundation

private let sampleRate = 16_000

private func cString(_ body: (UnsafeMutablePointer<CChar>, Int) -> OpaquePointer?) throws -> OpaquePointer {
    var error = [CChar](repeating: 0, count: 512)
    let result = error.withUnsafeMutableBufferPointer { body($0.baseAddress!, $0.count) }
    if let result { return result }
    let reason = String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    throw TinyASRError.loadFailed(reason)
}

// The wrappers own one C object each. They are only touched on the engine's queue.
private final class Recognizer {
    let pointer: OpaquePointer

    init(model: URL, vad: URL, paragraphs: URL, threads: Int) throws {
        pointer = try cString { tinyasr_load_file(model.path, vad.path, $0, $1) }
        tinyasr_set_threads(pointer, UInt32(threads))
        // Optional: without it there are simply no paragraph breaks.
        _ = tinyasr_set_para_file(pointer, paragraphs.path, nil, 0)
    }

    deinit { tinyasr_free(pointer) }
}

private final class Identifier {
    let pointer: OpaquePointer

    init(model: URL, vad: URL, threads: Int) throws {
        let data = try Data(contentsOf: model)
        guard let loaded = data.withUnsafeBytes({ tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) })
        else { throw TinyASRError.loadFailed("invalid language identification model") }
        pointer = loaded
        tinylid_set_threads(pointer, UInt32(threads))
        let vadData = try Data(contentsOf: vad)
        let status = vadData.withUnsafeBytes {
            tinylid_set_vad(pointer, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
        }
        if status != 0 { throw TinyASRError.loadFailed("invalid VAD model") }
    }

    deinit { tinylid_free(pointer) }

    func speechSeconds(_ samples: [Float]) -> Double {
        var speech = [Float](repeating: 0, count: samples.count)
        let count = tinylid_speech(pointer, samples, samples.count, &speech)
        return Double(max(0, count)) / Double(sampleRate)
    }

    func detect(_ samples: [Float]) -> LanguageDetection? {
        var code = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        let found = tinylid_detect(pointer, samples, samples.count, "en,fa", &code, code.count, &probability)
        guard found == 1,
              let language = SpeechLanguage(rawValue: String(decoding: code.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
                                                             as: UTF8.self))
        else { return nil }
        return LanguageDetection(language: language, probability: probability)
    }
}

private final class LiveStream {
    let pointer: OpaquePointer
    private let model: Recognizer // keeps the models alive as long as the session

    init(_ model: Recognizer, language: SpeechLanguage) throws {
        self.model = model
        pointer = try cString { tinyasr_session_new(model.pointer, language.rawValue, nil, 0, 0, $0, $1) }
    }

    deinit { tinyasr_session_free(pointer) }
}

private final class FileJob {
    let pointer: OpaquePointer
    private let model: Recognizer
    let language: SpeechLanguage
    var transcript = TranscriptAssembler()

    init(_ model: Recognizer, language: SpeechLanguage) throws {
        self.model = model
        self.language = language
        pointer = try cString { tinyasr_file_new(model.pointer, language.rawValue, 0, $0, $1) }
    }

    deinit { tinyasr_file_free(pointer) }

    func drain() throws {
        while let json = tinyasr_file_next(pointer) {
            try transcript.append(wordsJSON: String(cString: json))
        }
    }
}

private final class Live {
    let mode: LanguageMode
    var stream: LiveStream?
    var language: SpeechLanguage?
    var transcript = TranscriptAssembler()
    /// Audio held back while auto mode has not decided yet.
    var pending: [Float] = []
    var checkedAt = 0
    /// Kept for the second pass; emptied once over the cap.
    var recording: [Float] = []
    var overCap = false

    init(mode: LanguageMode) { self.mode = mode }
}

/// Identifies a live session.
public struct SessionID: Hashable, Sendable {
    private let raw = UUID()
}

struct FileID: Hashable, Sendable {
    private let raw = UUID()
}

/// Owns every tinyasr / tinylid object. All inference runs on its own high priority queue.
public actor TinyASREngine {
    private let queue = DispatchSerialQueue(label: "TinyDictate.inference", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    public nonisolated let modelDirectory: URL
    private var idleTimeout: Duration?
    private let secondPassLimit: Int
    private let threads = TinyASREngine.performanceCores()

    private var recognizers: [String: Recognizer] = [:]
    private var identifier: Identifier?
    private var sessions: [SessionID: Live] = [:]
    private var files: [FileID: FileJob] = [:]
    /// Sessions in `finish`, which still use the models.
    private var finishing = 0
    private var unloadRequested = false
    private var idleTask: Task<Void, Never>?

    /// - Parameters:
    ///   - idleTimeout: unload the models after this long without use; nil keeps them.
    ///   - secondPassLimit: longest recording that is transcribed again on `finish`; zero disables the second pass.
    public init(modelDirectory: URL = ModelManager.defaultDirectory, idleTimeout: Duration? = .seconds(300),
                secondPassLimit: Duration = .seconds(1800)) {
        self.modelDirectory = modelDirectory
        self.idleTimeout = idleTimeout
        self.secondPassLimit = Int(secondPassLimit.components.seconds) * sampleRate
    }

    private static func performanceCores() -> Int {
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 else {
            return max(1, ProcessInfo.processInfo.activeProcessorCount / 2)
        }
        return Int(count)
    }

    // MARK: Models

    public var isLoaded: Bool { !recognizers.isEmpty || identifier != nil }

    private var isBusy: Bool { !sessions.isEmpty || !files.isEmpty || finishing > 0 }

    public func setIdleTimeout(_ timeout: Duration?) {
        idleTimeout = timeout
        scheduleIdleUnload()
    }

    /// Loads ahead of use (everything else also loads on demand). Nil loads the English/Persian set.
    public func load(_ language: SpeechLanguage? = nil) throws {
        _ = try recognizer(for: language ?? .english)
        _ = try languageID()
        scheduleIdleUnload()
    }

    /// Frees the models. While something is being transcribed this returns false and unloads afterwards.
    @discardableResult
    public func unload() -> Bool {
        if isBusy {
            unloadRequested = true
            return false
        }
        idleTask?.cancel()
        unloadRequested = false
        recognizers = [:]
        identifier = nil
        return true
    }

    private func url(_ name: String) throws -> URL {
        let url = modelDirectory.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path) else { throw TinyASRError.modelMissing(name) }
        return url
    }

    private func recognizer(for language: SpeechLanguage) throws -> Recognizer {
        idleTask?.cancel()
        let dedicated = modelDirectory.appending(path: ModelFile.persian).path
        let name = language == .persian && FileManager.default.fileExists(atPath: dedicated)
            ? ModelFile.persian : ModelFile.englishPersian
        if let loaded = recognizers[name] { return loaded }
        let loaded = try Recognizer(model: url(name), vad: url(ModelFile.vad),
                                    paragraphs: modelDirectory.appending(path: ModelFile.paragraphs), threads: threads)
        recognizers[name] = loaded
        return loaded
    }

    private func languageID() throws -> Identifier {
        idleTask?.cancel()
        if let identifier { return identifier }
        let loaded = try Identifier(model: url(ModelFile.languageID), vad: url(ModelFile.vad), threads: threads)
        identifier = loaded
        return loaded
    }

    /// Call whenever something that used the models ends.
    private func scheduleIdleUnload() {
        idleTask?.cancel()
        guard !isBusy else { return }
        if unloadRequested {
            unload()
        } else if let idleTimeout, isLoaded {
            idleTask = Task { [weak self] in
                guard (try? await Task.sleep(for: idleTimeout)) != nil else { return }
                await self?.idleExpired()
            }
        }
    }

    private func idleExpired() {
        if !Task.isCancelled && !isBusy { unload() }
    }

    // MARK: Language

    /// Which of English and Persian is spoken in 16 kHz mono audio; nil without speech.
    public func detectLanguage(_ samples: [Float]) throws -> LanguageDetection? {
        defer { scheduleIdleUnload() }
        return try languageID().detect(samples)
    }

    // MARK: Live

    public func startSession(_ mode: LanguageMode) throws -> SessionID {
        let live = Live(mode: mode)
        do {
            if let language = mode.fixed {
                try open(live, language: language)
            } else {
                _ = try languageID()
                _ = try recognizer(for: .english)
            }
        } catch {
            scheduleIdleUnload()
            throw error
        }
        let id = SessionID()
        sessions[id] = live
        return id
    }

    /// Feeds 16 kHz mono audio and returns the text so far.
    @discardableResult
    public func push(_ samples: [Float], to id: SessionID) throws -> TranscriptSnapshot {
        guard let live = sessions[id] else { throw TinyASRError.unknownSession }
        keep(samples, of: live)
        if live.stream != nil {
            try feed(live, samples)
        } else {
            live.pending += samples
            try decideIfReady(live)
        }
        return live.transcript.snapshot(language: live.language)
    }

    /// Ends the session and returns the final text (from the second pass when possible).
    public func finish(_ id: SessionID) async throws -> TranscriptSnapshot {
        guard let live = sessions.removeValue(forKey: id) else { throw TinyASRError.unknownSession }
        finishing += 1
        defer {
            finishing -= 1
            scheduleIdleUnload()
        }
        if live.stream == nil {
            guard !live.pending.isEmpty else { return TranscriptSnapshot(language: live.mode.fixed) }
            try open(live, language: languageID().detect(live.pending)?.language ?? .english)
        }
        if let stream = live.stream, let json = tinyasr_session_finish(stream.pointer) {
            try live.transcript.apply(json: String(cString: json))
        }
        live.stream = nil
        live.transcript.clearPartial()
        var result = live.transcript.snapshot(language: live.language)
        if let language = live.language, !live.recording.isEmpty,
           let better = try? await transcribe(live.recording, language: language), !better.isEmpty {
            result.committed = better
        }
        return result
    }

    /// Discards the session.
    public func cancel(_ id: SessionID) {
        sessions[id] = nil
        scheduleIdleUnload()
    }

    private func keep(_ samples: [Float], of live: Live) {
        guard !live.overCap else { return }
        if live.recording.count + samples.count > secondPassLimit {
            live.overCap = true
            live.recording = []
        } else {
            live.recording += samples
        }
    }

    private func open(_ live: Live, language: SpeechLanguage) throws {
        live.stream = try LiveStream(recognizer(for: language), language: language)
        live.language = language
        let held = live.pending
        live.pending = []
        // In pieces, as it would have arrived.
        for start in stride(from: 0, to: held.count, by: sampleRate / 2) {
            try feed(live, Array(held[start..<min(start + sampleRate / 2, held.count)]))
        }
    }

    private func feed(_ live: Live, _ samples: [Float]) throws {
        guard let stream = live.stream, let json = tinyasr_session_push(stream.pointer, samples, samples.count)
        else { return }
        try live.transcript.apply(json: String(cString: json))
    }

    /// Auto mode: decide once about 2.5 s of speech has been heard.
    private func decideIfReady(_ live: Live) throws {
        let count = live.pending.count
        guard count >= 5 * sampleRate / 2, count - live.checkedAt >= sampleRate / 2 else { return }
        live.checkedAt = count
        let lid = try languageID()
        let speech = lid.speechSeconds(live.pending)
        if speech >= 2.5 || (count >= 20 * sampleRate && speech >= 0.25) {
            try open(live, language: lid.detect(live.pending)?.language ?? .english)
        } else if count >= 20 * sampleRate {
            // Long silence: don't let the buffer grow.
            live.pending.removeFirst(count - 2 * sampleRate)
            live.checkedAt = 0
        }
    }

    // MARK: Recordings

    /// Full-context transcription of 16 kHz mono audio held in memory.
    public func transcribe(_ samples: [Float], language: SpeechLanguage) async throws -> String {
        let id = try openFile(language)
        defer { closeFile(id) }
        for start in stride(from: 0, to: samples.count, by: 5 * sampleRate) {
            try Task.checkCancellation()
            try feedFile(id, Array(samples[start..<min(start + 5 * sampleRate, samples.count)]))
            await Task.yield() // let live audio in between
        }
        return try finishFile(id).text
    }

    func openFile(_ language: SpeechLanguage) throws -> FileID {
        do {
            let job = try FileJob(recognizer(for: language), language: language)
            let id = FileID()
            files[id] = job
            return id
        } catch {
            scheduleIdleUnload()
            throw error
        }
    }

    /// Returns the text so far and the position recognized, in seconds.
    @discardableResult
    func feedFile(_ id: FileID, _ samples: [Float]) throws -> (snapshot: TranscriptSnapshot, position: Double) {
        guard let job = files[id] else { throw TinyASRError.unknownSession }
        tinyasr_file_push(job.pointer, samples, samples.count)
        try job.drain()
        return (job.transcript.snapshot(language: job.language), Double(tinyasr_file_position(job.pointer)))
    }

    func finishFile(_ id: FileID) throws -> TranscriptSnapshot {
        guard let job = files[id] else { throw TinyASRError.unknownSession }
        tinyasr_file_finish(job.pointer)
        try job.drain()
        return job.transcript.snapshot(language: job.language)
    }

    func closeFile(_ id: FileID) {
        files[id] = nil
        scheduleIdleUnload()
    }
}
