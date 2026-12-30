import XCTest
@testable import TinyDictateCore

final class TmpNetworkTests: XCTestCase {
    func testReal() async throws {
        let manager = ModelManager(directory: URL(filePath: "/private/tmp/claude-501/s/943081440595/scratchpad/netmodels"))
        var last: [String: Int64] = [:]
        var events = 0
        for try await p in manager.download(includeOptional: true) { last[p.file] = p.bytesReceived; events += 1 }
        print("NET \(last) events \(events)")
        let engine = TinyASREngine(modelDirectory: manager.directory)
        for try await u in engine.transcribeFile(URL(filePath: "/private/tmp/claude-501/s/943081440595/scratchpad/clip/fa_sample.flac"), mode: .auto) where u.isFinal { print("NET FA(fa.tzf) \(u.text)") }
        var n = 0
        for try await c in AudioFileDecoder.decode(URL(filePath: "/private/tmp/claude-501/s/943081440595/scratchpad/clip/med.ogg")) { n += c.samples.count; if n > 160_000 { break } }
        print("NET ogg samples \(n)")
    }
}
