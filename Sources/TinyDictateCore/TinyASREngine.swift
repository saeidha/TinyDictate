import CTinyASR
import Foundation

fileprivate let sampleRate = 16_000

private enum CInterop {

    static func create(_ body: (UnsafeMutablePointer<CChar>, Int) -> OpaquePointer?) throws -> OpaquePointer {

        var error = [CChar](repeating: 0, count: 512)
        let result = error.withUnsafeMutableBufferPointer { body($0.baseAddress!, $0.count) }
        if let result { return result }
        throw TinyASRError.loadFailed(Self.string(error))
    }

    static func string(_ buffer: [CChar]) -> String {

        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

private final class Recognizer {

    // MARK: - Initializer
    init(model: URL, vad: URL, paragraphs: URL, threads: Int) throws {

        self.pointer = try CInterop.create { tinyasr_load_file(model.path, vad.path, $0, $1) }
        tinyasr_set_threads(self.pointer, UInt32(threads))
        _ = tinyasr_set_para_file(self.pointer, paragraphs.path, nil, 0)
    }

    // MARK: - Life Cycle
    deinit {

        tinyasr_free(self.pointer)
        #if DEBUG
        print("🗑 Recognizer")
        #endif
    }

    // MARK: - Public Properties
    let pointer: OpaquePointer
}

private final class Identifier {

    // MARK: - Initializer
    init(model: URL, vad: URL, threads: Int) throws {

        let data = try Data(contentsOf: model)
        guard let loaded = data.withUnsafeBytes({ tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) })
        else { throw TinyASRError.loadFailed("invalid language identification model") }
        self.pointer = loaded
        tinylid_set_threads(self.pointer, UInt32(threads))
        let vadData = try Data(contentsOf: vad)
        let status = vadData.withUnsafeBytes {

            tinylid_set_vad(loaded, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
        }
        if status != 0 { throw TinyASRError.loadFailed("invalid VAD model") }
    }

    // MARK: - Life Cycle
    deinit {

        tinylid_free(self.pointer)
        #if DEBUG
        print("🗑 Identifier")
        #endif
    }

    // MARK: - Private Properties
    private let pointer: OpaquePointer

    // MARK: - Public Methods
    func speechSeconds(_ samples: [Float]) -> Double {

        var speech = [Float](repeating: 0, count: samples.count)
        let count = tinylid_speech(self.pointer, samples, samples.count, &speech)
        return Double(max(0, count)) / Double(sampleRate)
    }

    func detect(_ samples: [Float]) -> LanguageDetection? {

        var code = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        let found = tinylid_detect(self.pointer, samples, samples.count, "en,fa", &code, code.count, &probability)
        guard found == 1, let language = SpeechLanguage(rawValue: CInterop.string(code)) else { return nil }
        return LanguageDetection(language: language, probability: probability)
    }
}

private final class LiveStream {

    // MARK: - Dependency
    private let model: Recognizer

    // MARK: - Initializer
    init(_ model: Recognizer, language: SpeechLanguage) throws {

        self.model = model
        self.pointer = try CInterop.create { tinyasr_session_new(model.pointer, language.rawValue, nil, 0, 0, $0, $1) }
    }

    // MARK: - Life Cycle
    deinit {

        tinyasr_session_free(self.pointer)
        #if DEBUG
        print("🗑 LiveStream")
        #endif
    }

    // MARK: - Public Properties
    let pointer: OpaquePointer
}

private final class FileJob {

    // MARK: - Dependency
    private let model: Recognizer

    // MARK: - Initializer
    init(_ model: Recognizer, language: SpeechLanguage) throws {

        self.model = model
        self.language = language
        self.pointer = try CInterop.create { tinyasr_file_new(model.pointer, language.rawValue, 0, $0, $1) }
    }

    // MARK: - Life Cycle
    deinit {

        tinyasr_file_free(self.pointer)
        #if DEBUG
        print("🗑 FileJob")
        #endif
    }

    // MARK: - Public Properties
    let pointer: OpaquePointer
    let language: SpeechLanguage
    private(set) var transcript = TranscriptAssembler()

    // MARK: - Public Methods
    func drain() throws {

        while let json = tinyasr_file_next(self.pointer) {

            try self.transcript.append(wordsJSON: String(cString: json))
        }
    }
}

private final class Live {

    // MARK: - Initializer
    init(mode: LanguageMode) {

        self.mode = mode
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 Live")
        #endif
    }

    // MARK: - Public Properties
    let mode: LanguageMode
    var stream: LiveStream?
    var language: SpeechLanguage?
    var transcript = TranscriptAssembler()
    var pending: [Float] = []
    var checkedAt = 0
    var recording: [Float] = []
    var isOverCap = false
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

    // MARK: - Initializer
    /// - Parameters:
    ///   - idleTimeout: unload the models after this long without use; nil keeps them.
    ///   - secondPassLimit: longest recording that is transcribed again on `finish`; zero disables the second pass.
    public init(modelDirectory: URL = ModelManager.defaultDirectory, idleTimeout: Duration? = .seconds(300),
                secondPassLimit: Duration = .seconds(1800)) {

        self.modelDirectory = modelDirectory
        self.idleTimeout = idleTimeout
        self.secondPassLimit = Int(secondPassLimit.components.seconds) * sampleRate
    }

    // MARK: - Private Properties
    private let queue = DispatchSerialQueue(label: "TinyDictate.inference", qos: .userInitiated)
    private var idleTimeout: Duration?
    private let secondPassLimit: Int
    private let threads = TinyASREngine.performanceCores()
    private var recognizers: [String: Recognizer] = [:]
    private var identifier: Identifier?
    private var sessions: [SessionID: Live] = [:]
    private var files: [FileID: FileJob] = [:]
    private var finishingCount = 0
    private var isUnloadRequested = false
    private var idleTask: Task<Void, Never>?

    // MARK: - Public Properties
    public nonisolated var unownedExecutor: UnownedSerialExecutor { self.queue.asUnownedSerialExecutor() }
    public nonisolated let modelDirectory: URL
    public var isLoaded: Bool { !self.recognizers.isEmpty || self.identifier != nil }

    // MARK: - Public Methods
    public func setIdleTimeout(_ timeout: Duration?) {

        self.idleTimeout = timeout
        self.scheduleIdleUnload()
    }

    /// Loads ahead of use (everything else also loads on demand). Nil loads the English/Persian set.
    public func load(_ language: SpeechLanguage? = nil) throws {

        _ = try self.recognizer(for: language ?? .english)
        _ = try self.languageID()
        self.scheduleIdleUnload()
    }

    /// Frees the models. While something is being transcribed this returns false and unloads afterwards.
    @discardableResult
    public func unload() -> Bool {

        if self.isBusy {

            self.isUnloadRequested = true
            return false
        }
        self.idleTask?.cancel()
        self.isUnloadRequested = false
        self.recognizers = [:]
        self.identifier = nil
        return true
    }

    /// Which of English and Persian is spoken in 16 kHz mono audio; nil without speech.
    public func detectLanguage(_ samples: [Float]) throws -> LanguageDetection? {

        defer { self.scheduleIdleUnload() }
        return try self.languageID().detect(samples)
    }

    public func startSession(_ mode: LanguageMode) throws -> SessionID {

        let live = Live(mode: mode)
        do {

            if let language = mode.fixed {

                try self.open(live, language: language)
            } else {

                _ = try self.languageID()
                _ = try self.recognizer(for: .english)
            }
        } catch {

            self.scheduleIdleUnload()
            throw error
        }
        let id = SessionID()
        self.sessions[id] = live
        return id
    }

    /// Feeds 16 kHz mono audio and returns the text so far.
    @discardableResult
    public func push(_ samples: [Float], to id: SessionID) throws -> TranscriptSnapshot {

        guard let live = self.sessions[id] else { throw TinyASRError.unknownSession }
        self.keep(samples, of: live)
        if live.stream != nil {

            try self.feed(live, samples)
        } else {

            live.pending += samples
            try self.decideIfReady(live)
        }
        return live.transcript.snapshot(language: live.language)
    }

    /// Ends the session and returns the final text (from the second pass when possible).
    public func finish(_ id: SessionID) async throws -> TranscriptSnapshot {

        guard let live = self.sessions.removeValue(forKey: id) else { throw TinyASRError.unknownSession }
        self.finishingCount += 1
        defer {

            self.finishingCount -= 1
            self.scheduleIdleUnload()
        }
        if live.stream == nil {

            guard !live.pending.isEmpty else { return TranscriptSnapshot(language: live.mode.fixed) }
            try self.open(live, language: self.languageID().detect(live.pending)?.language ?? .english)
        }
        if let stream = live.stream, let json = tinyasr_session_finish(stream.pointer) {

            try live.transcript.apply(json: String(cString: json))
        }
        live.stream = nil
        live.transcript.clearPartial()
        var result = live.transcript.snapshot(language: live.language)
        if let language = live.language, !live.recording.isEmpty,
           let better = try? await self.transcribe(live.recording, language: language), !better.isEmpty {

            result.committed = better
        }
        return result
    }

    /// Discards the session.
    public func cancel(_ id: SessionID) {

        self.sessions[id] = nil
        self.scheduleIdleUnload()
    }

    /// Full-context transcription of 16 kHz mono audio held in memory.
    public func transcribe(_ samples: [Float], language: SpeechLanguage) async throws -> String {

        let id = try self.openFile(language)
        defer { self.closeFile(id) }
        for start in stride(from: 0, to: samples.count, by: 5 * sampleRate) {

            try Task.checkCancellation()
            try self.feedFile(id, Array(samples[start..<min(start + 5 * sampleRate, samples.count)]))
            await Task.yield()
        }
        return try self.finishFile(id).text
    }

    func openFile(_ language: SpeechLanguage) throws -> FileID {

        do {

            let job = try FileJob(self.recognizer(for: language), language: language)
            let id = FileID()
            self.files[id] = job
            return id
        } catch {

            self.scheduleIdleUnload()
            throw error
        }
    }

    /// Returns the text so far and the position recognized, in seconds.
    @discardableResult
    func feedFile(_ id: FileID, _ samples: [Float]) throws -> (snapshot: TranscriptSnapshot, position: Double) {

        guard let job = self.files[id] else { throw TinyASRError.unknownSession }
        tinyasr_file_push(job.pointer, samples, samples.count)
        try job.drain()
        return (job.transcript.snapshot(language: job.language), Double(tinyasr_file_position(job.pointer)))
    }

    func finishFile(_ id: FileID) throws -> TranscriptSnapshot {

        guard let job = self.files[id] else { throw TinyASRError.unknownSession }
        tinyasr_file_finish(job.pointer)
        try job.drain()
        return job.transcript.snapshot(language: job.language)
    }

    func closeFile(_ id: FileID) {

        self.files[id] = nil
        self.scheduleIdleUnload()
    }

    // MARK: - Private Methods
    private static func performanceCores() -> Int {

        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 else {

            return max(1, ProcessInfo.processInfo.activeProcessorCount / 2)
        }
        return Int(count)
    }

    private var isBusy: Bool { !self.sessions.isEmpty || !self.files.isEmpty || self.finishingCount > 0 }

    private func url(_ name: String) throws -> URL {

        let url = self.modelDirectory.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path) else { throw TinyASRError.modelMissing(name) }
        return url
    }

    private func recognizer(for language: SpeechLanguage) throws -> Recognizer {

        self.idleTask?.cancel()
        let dedicated = self.modelDirectory.appending(path: ModelFile.persian).path
        let name = language == .persian && FileManager.default.fileExists(atPath: dedicated)
            ? ModelFile.persian : ModelFile.englishPersian
        if let loaded = self.recognizers[name] { return loaded }
        let loaded = try Recognizer(model: self.url(name), vad: self.url(ModelFile.vad),
                                    paragraphs: self.modelDirectory.appending(path: ModelFile.paragraphs),
                                    threads: self.threads)
        self.recognizers[name] = loaded
        return loaded
    }

    private func languageID() throws -> Identifier {

        self.idleTask?.cancel()
        if let identifier = self.identifier { return identifier }
        let loaded = try Identifier(model: self.url(ModelFile.languageID), vad: self.url(ModelFile.vad),
                                    threads: self.threads)
        self.identifier = loaded
        return loaded
    }

    private func scheduleIdleUnload() {

        self.idleTask?.cancel()
        guard !self.isBusy else { return }
        if self.isUnloadRequested {

            self.unload()
        } else if let idleTimeout = self.idleTimeout, self.isLoaded {

            self.idleTask = Task { [weak self] in

                guard (try? await Task.sleep(for: idleTimeout)) != nil else { return }
                await self?.idleExpired()
            }
        }
    }

    private func idleExpired() {

        if !Task.isCancelled && !self.isBusy { self.unload() }
    }

    private func keep(_ samples: [Float], of live: Live) {

        guard !live.isOverCap else { return }
        if live.recording.count + samples.count > self.secondPassLimit {

            live.isOverCap = true
            live.recording = []
        } else {

            live.recording += samples
        }
    }

    private func open(_ live: Live, language: SpeechLanguage) throws {

        live.stream = try LiveStream(self.recognizer(for: language), language: language)
        live.language = language
        let held = live.pending
        live.pending = []
        for start in stride(from: 0, to: held.count, by: sampleRate / 2) {

            try self.feed(live, Array(held[start..<min(start + sampleRate / 2, held.count)]))
        }
    }

    private func feed(_ live: Live, _ samples: [Float]) throws {

        guard let stream = live.stream, let json = tinyasr_session_push(stream.pointer, samples, samples.count)
        else { return }
        try live.transcript.apply(json: String(cString: json))
    }

    private func decideIfReady(_ live: Live) throws {

        let count = live.pending.count
        guard count >= 5 * sampleRate / 2, count - live.checkedAt >= sampleRate / 2 else { return }
        live.checkedAt = count
        let lid = try self.languageID()
        let speech = lid.speechSeconds(live.pending)
        if speech >= 2.5 || (count >= 20 * sampleRate && speech >= 0.25) {

            try self.open(live, language: lid.detect(live.pending)?.language ?? .english)
        } else if count >= 20 * sampleRate {

            live.pending.removeFirst(count - 2 * sampleRate)
            live.checkedAt = 0
        }
    }
}
