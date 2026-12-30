import XCTest
@testable import TinyDictateCore

/// Real recognition with the submodule's models.
final class RecognitionTests: XCTestCase {
    nonisolated(unsafe) private static var directory: URL!
    private static var models: URL { directory.appending(path: "models") }
    private static var english: URL { directory.appending(path: "english.aiff") }

    override class func setUp() {
        do {
            directory = try makeTemporaryDirectory()
            try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
            for file in ModelFile.catalog where file.isRequired {
                try Gzip.decompress(submoduleModels.appending(path: "\(file.name).gz"),
                                    to: models.appending(path: file.name))
            }
            try runTool("/usr/bin/say", ["-v", "Samantha", "-o", english.path,
                                     "The quick brown fox jumps over the lazy dog. Tomorrow we will visit the old library."])
        } catch {
            XCTFail("setup failed: \(error)")
        }
    }

    override class func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private var persianSample: URL {
        get throws { try XCTUnwrap(Bundle.module.url(forResource: "Resources/fa_sample", withExtension: "flac")) }
    }

    private func samples(_ url: URL) async throws -> [Float] {
        var samples: [Float] = []
        for try await chunk in AudioFileDecoder.decode(url) { samples += chunk.samples }
        return samples
    }

    private func transcribe(_ engine: TinyASREngine, _ url: URL, _ mode: LanguageMode) async throws
        -> FileTranscriptionUpdate {
        var updates: [FileTranscriptionUpdate] = []
        for try await update in engine.transcribeFile(url, mode: mode) { updates.append(update) }
        let last = try XCTUnwrap(updates.last)
        XCTAssertTrue(last.isFinal)
        XCTAssertEqual(last.progress, 1)
        return last
    }

    private func assertEnglish(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let lower = text.lowercased()
        for word in ["quick", "brown", "fox", "lazy dog", "tomorrow", "library"] {
            XCTAssertTrue(lower.contains(word), "missing \(word) in: \(text)", file: file, line: line)
        }
    }

    /// The article title, which the clip reads out.
    private func assertPersian(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(TextDirection.isRightToLeft(text), file: file, line: line)
        for word in ["فیزیک", "پزشکی"] {
            XCTAssertTrue(text.contains(word), "missing \(word) in: \(text)", file: file, line: line)
        }
    }

    func testDetection() async throws {
        let engine = TinyASREngine(modelDirectory: Self.models)
        let english = try await engine.detectLanguage(samples(Self.english))
        let persian = try await engine.detectLanguage(samples(persianSample))
        let silence = try await engine.detectLanguage([Float](repeating: 0, count: 48_000))
        print("DETECT en: \(String(describing: english)) fa: \(String(describing: persian))")
        XCTAssertEqual(english?.language, .english)
        XCTAssertEqual(persian?.language, .persian)
        XCTAssertNil(silence)
    }

    func testFilesWithAutoDetection() async throws {
        let engine = TinyASREngine(modelDirectory: Self.models)
        let english = try await transcribe(engine, Self.english, .auto)
        print("FILE EN: \(english.text)")
        XCTAssertEqual(english.language, .english)
        assertEnglish(english.text)
        let persian = try await transcribe(engine, persianSample, .auto)
        print("FILE FA: \(persian.text)")
        XCTAssertEqual(persian.language, .persian)
        assertPersian(persian.text)
    }

    private func live(_ url: URL, mode: LanguageMode, secondPass: Duration)
        async throws -> (partials: Int, final: TranscriptSnapshot) {
        let engine = TinyASREngine(modelDirectory: Self.models, secondPassLimit: secondPass)
        let audio = try await samples(url)
        let id = try await engine.startSession(mode)
        var updates = 0
        for start in stride(from: 0, to: audio.count, by: 1600) {
            let snapshot = try await engine.push(Array(audio[start..<min(start + 1600, audio.count)]), to: id)
            if !snapshot.text.isEmpty { updates += 1 }
        }
        return (updates, try await engine.finish(id))
    }

    func testLiveAutoWithAndWithoutSecondPass() async throws {
        for secondPass in [Duration.seconds(1800), .zero] {
            let english = try await live(Self.english, mode: .auto, secondPass: secondPass)
            print("LIVE EN (second pass \(secondPass)): \(english.final.text)")
            XCTAssertGreaterThan(english.partials, 0)
            XCTAssertEqual(english.final.language, .english)
            XCTAssertEqual(english.final.partial, "")
            assertEnglish(english.final.text)

            let persian = try await live(persianSample, mode: .auto, secondPass: secondPass)
            print("LIVE FA (second pass \(secondPass)): \(persian.final.text)")
            XCTAssertEqual(persian.final.language, .persian)
            assertPersian(persian.final.text)
        }
    }

    func testStoppingBeforeDetectionKeepsTheWords() async throws {
        let engine = TinyASREngine(modelDirectory: Self.models)
        let audio = try await samples(Self.english)
        let id = try await engine.startSession(.auto)
        let early = try await engine.push(Array(audio.prefix(32_000)), to: id)
        XCTAssertNil(early.language)
        let final = try await engine.finish(id)
        print("LIVE EN short: \(final.text)")
        XCTAssertEqual(final.language, .english)
        XCTAssertTrue(final.text.lowercased().contains("quick"), final.text)
    }

    func testUnloadWaitsForSessionAndReloads() async throws {
        let engine = TinyASREngine(modelDirectory: Self.models, idleTimeout: .milliseconds(50))
        let id = try await engine.startSession(.english)
        try await Task.sleep(for: .milliseconds(150))
        var loaded = await engine.isLoaded
        XCTAssertTrue(loaded, "a live session keeps the models")
        let unloaded = await engine.unload()
        XCTAssertFalse(unloaded)
        _ = try await engine.push([Float](repeating: 0, count: 16_000), to: id)
        await engine.cancel(id)
        loaded = await engine.isLoaded
        XCTAssertFalse(loaded, "deferred unload")
        try await engine.load()
        try await Task.sleep(for: .milliseconds(300))
        loaded = await engine.isLoaded
        XCTAssertFalse(loaded, "idle unload")
        let again = try await transcribe(engine, Self.english, .english)
        assertEnglish(again.text)
    }

    func testMissingModelAndCancellation() async throws {
        let empty = TinyASREngine(modelDirectory: Self.directory.appending(path: "none"))
        do {
            _ = try await empty.startSession(.english)
            XCTFail("started without models")
        } catch {
            XCTAssertEqual(error as? TinyASRError, .modelMissing(ModelFile.englishPersian))
        }
        let engine = TinyASREngine(modelDirectory: Self.models)
        let url = try persianSample
        let task = Task {
            for try await _ in engine.transcribeFile(url, mode: .persian) {}
        }
        task.cancel()
        _ = await task.result
        // The cancelled job releases the models shortly after.
        var unloaded = false
        for _ in 0..<200 where !unloaded {
            unloaded = await engine.unload()
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(unloaded)
    }
}
