import AVFoundation
import XCTest
@testable import TinyDictateCore

final class GzipTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {

        directory = try makeTemporaryDirectory()
    }

    override func tearDownWithError() throws {

        try FileManager.default.removeItem(at: directory)
    }

    func testRoundTripOfLargeAndConcatenatedData() throws {

        var data = Data((0..<700_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 9) })
        data.append(Data(repeating: 0, count: 2_000_000))
        let plain = directory.appending(path: "plain")
        try data.write(to: plain)
        let zipped = try gzip(plain)
        let out = directory.appending(path: "out")
        try Gzip.decompress(zipped, to: out)
        XCTAssertEqual(try Data(contentsOf: out), data)

        let twice = directory.appending(path: "twice.gz")
        try (Data(contentsOf: zipped) + Data(contentsOf: zipped)).write(to: twice)
        try Gzip.decompress(twice, to: out)
        XCTAssertEqual(try Data(contentsOf: out), data + data)
    }

    func testTruncatedAndCorruptInputThrow() throws {

        let plain = directory.appending(path: "plain")
        try Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0 % 251) }).write(to: plain)
        var bytes = try Data(contentsOf: gzip(plain))
        let bad = directory.appending(path: "bad.gz")
        let out = directory.appending(path: "out")
        try bytes.prefix(bytes.count - 4).write(to: bad)
        XCTAssertThrowsError(try Gzip.decompress(bad, to: out))
        bytes[bytes.count - 8] ^= 0xFF
        try bytes.write(to: bad)
        XCTAssertThrowsError(try Gzip.decompress(bad, to: out))
        try Data("not gzip".utf8).write(to: bad)
        XCTAssertThrowsError(try Gzip.decompress(bad, to: out))
    }
}

final class TranscriptTests: XCTestCase {

    func testCommitPartialReplaceAndParagraphs() throws {

        var transcript = TranscriptAssembler()
        try transcript.apply(json: #"[{"type":"partial","open":[{"text":"Hel","start":0,"end":1}],"tail":[]}]"#)
        XCTAssertEqual(transcript.snapshot(language: .english).text, "Hel")
        try transcript.apply(json: """
        [{"type":"commit","words":[{"text":"Hello","start":0,"end":1},{"text":"there.","start":1,"end":2}]},
         {"type":"partial","open":[{"text":"How","start":2,"end":3}],"tail":[{"text":"are","start":3,"end":4}]},
         {"type":"eou","at":2.0,"p":0.9}]
        """)
        var snapshot = transcript.snapshot(language: .english)
        XCTAssertEqual(snapshot.committed, "Hello there.")
        XCTAssertEqual(snapshot.partial, " How are")
        try transcript.apply(json: """
        [{"type":"replace","words":[{"text":"Hello.","start":0,"end":1},{"text":"\\n\\n","start":1,"end":1,"join":true},
        {"text":"Bye","start":1,"end":2,"join":true},{"text":"now","start":2,"end":3}]}]
        """)
        snapshot = transcript.snapshot(language: .english)
        XCTAssertEqual(snapshot.text, "Hello.\n\nBye now")
        XCTAssertEqual(snapshot.partial, "")
    }

    func testFileWordsAndJoin() throws {

        var transcript = TranscriptAssembler()
        try transcript.append(wordsJSON: #"[{"text":"中","start":0,"end":1},{"text":"文","start":1,"end":2,"join":true}]"#)
        try transcript.append(wordsJSON: #"[{"text":"ok","start":2,"end":3}]"#)
        XCTAssertEqual(transcript.snapshot(language: nil).text, "中文 ok")
    }

    func testTextDirection() {

        XCTAssertTrue(TextDirection.isRightToLeft("سلام"))
        XCTAssertTrue(TextDirection.isRightToLeft("  ۱۲، «فیزیک» physics"))
        XCTAssertTrue(TextDirection.isRightToLeft("שלום"))
        XCTAssertFalse(TextDirection.isRightToLeft("Hello سلام"))
        XCTAssertFalse(TextDirection.isRightToLeft("123 ..."))
        XCTAssertFalse(TextDirection.isRightToLeft(""))
    }
}

final class DecoderTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {

        directory = try makeTemporaryDirectory()
    }

    override func tearDownWithError() throws {

        try FileManager.default.removeItem(at: directory)
    }

    private func decode(_ url: URL, chunkSeconds: Double = 0.5) async throws -> (samples: [Float], progress: [Double]) {

        var samples: [Float] = []
        var progress: [Double] = []
        for try await chunk in AudioFileDecoder.decode(url, chunkSeconds: chunkSeconds) {

            XCTAssertLessThanOrEqual(chunk.samples.count, Int(chunkSeconds * 16_000))
            samples += chunk.samples
            progress.append(chunk.progress)
        }
        return (samples, progress)
    }

    /// A 3 s, 440 Hz stereo tone at 44.1 kHz in each container we promise, converted by the system tools.
    func testFormatsDecodeTo16kMono() async throws {

        let wav = directory.appending(path: "tone.wav")
        try writeTone(to: wav, seconds: 3, rate: 44_100)
        var files = [wav]
        for (name, arguments) in [("tone.m4a", ["-f", "m4af", "-d", "aac"]), ("tone.aac", ["-f", "adts", "-d", "aac"]),
                                  ("tone.flac", ["-f", "flac", "-d", "flac"]), ("tone.caf", ["-f", "caff", "-d", "LEI16"]),
                                  ("tone.mp4", ["-f", "mp4f", "-d", "aac"])] {

            let url = directory.appending(path: name)
            try runTool("/usr/bin/afconvert", arguments + [wav.path, url.path])
            files.append(url)
        }
        for url in files {

            let (samples, progress) = try await decode(url)
            XCTAssertEqual(Double(samples.count) / 16_000, 3, accuracy: 0.2, url.lastPathComponent)
            XCTAssertEqual(progress, progress.sorted(), url.lastPathComponent)
            XCTAssertEqual(progress.last, 1, url.lastPathComponent)
            // Amplitude 0.5 per channel; the system downmix may add up to 3 dB.
            XCTAssertEqual(AudioCaptureManager.meter(samples), 0.85, accuracy: 0.05, url.lastPathComponent)
        }
    }

    func testUnsupportedAndMissingFiles() async throws {

        let junk = directory.appending(path: "junk.mp3")
        try Data("this is not audio".utf8).write(to: junk)
        do {

            _ = try await decode(junk)
            XCTFail("junk decoded")
        } catch let error as AudioDecodingError {

            XCTAssertEqual(error, .unsupportedFormat("junk.mp3"))
        }
        do {

            _ = try await decode(directory.appending(path: "absent.wav"))
            XCTFail("missing file decoded")
        } catch is AudioDecodingError {}
    }

    func testResamplerKeepsLength() {

        let resampler = Resampler(sourceRate: 48_000)!
        var out: [Float] = []
        for _ in 0..<100 { out += resampler.convert([Float](repeating: 0.1, count: 4800)) }
        out += resampler.convert([], end: true)
        XCTAssertEqual(Double(out.count), 160_000, accuracy: 100)
    }
}

final class ModelManagerTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {

        directory = try makeTemporaryDirectory()
    }

    override func tearDownWithError() throws {

        try FileManager.default.removeItem(at: directory)
    }

    /// Downloads from the submodule through a file URL, so the real checksums are exercised without the network.
    func testDownloadVerifyInstallDelete() async throws {

        let manager = ModelManager(directory: directory.appending(path: "models"), baseURL: submoduleModels)
        let before = await manager.isReady
        XCTAssertFalse(before)
        var installed: [String] = []
        for try await progress in manager.download() where progress.phase == .installed {

            installed.append(progress.file)
        }
        XCTAssertEqual(installed, ModelFile.catalog.filter(\.isRequired).map(\.name))
        let ready = await manager.isReady
        let size = await manager.totalSizeOnDisk()
        XCTAssertTrue(ready)
        XCTAssertGreaterThan(size, 30_000_000)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: manager.directory.path).count, 4,
                       "no temporary files left")
        try await manager.deleteAll()
        let empty = await manager.totalSizeOnDisk()
        XCTAssertEqual(empty, 0)
    }

    func testChecksumMismatchInstallsNothing() async throws {

        let manager = ModelManager(directory: directory, baseURL: submoduleModels,
                                   catalog: [ModelFile(name: ModelFile.paragraphs, gzipSHA256: "00")],
                                   attempts: 2, retryDelay: .milliseconds(1))
        do {

            for try await _ in manager.download() {}
            XCTFail("accepted a wrong checksum")
        } catch {

            XCTAssertEqual(error as? ModelDownloadError, .checksumMismatch(ModelFile.paragraphs))
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    func testPinnedCommitMatchesSubmodule() throws {

        let head = try runTool("/usr/bin/git", ["-C", repositoryRoot.appending(path: "third_party/tinyasr").path,
                                            "rev-parse", "HEAD"])
        XCTAssertEqual(head.trimmingCharacters(in: .whitespacesAndNewlines), ModelManager.pinnedCommit)
    }
}
