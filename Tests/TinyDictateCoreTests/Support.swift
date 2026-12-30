import AVFoundation
import XCTest
@testable import TinyDictateCore

let repositoryRoot = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
let submoduleModels = repositoryRoot.appending(path: "third_party/tinyasr/models", directoryHint: .isDirectory)

func makeTemporaryDirectory() throws -> URL {

    let url = FileManager.default.temporaryDirectory.appending(path: "TinyDictateTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@discardableResult
func runTool(_ tool: String, _ arguments: [String]) throws -> String {

    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    process.standardOutput = pipe
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
    return String(decoding: output, as: UTF8.self)
}

func gzip(_ file: URL) throws -> URL {

    try runTool("/usr/bin/gzip", ["-kf", file.path])
    return file.appendingPathExtension("gz")
}

func writeTone(to url: URL, seconds: Double, rate: Double) throws {

    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * rate))!
    buffer.frameLength = buffer.frameCapacity
    for channel in 0..<2 {

        for i in 0..<Int(buffer.frameLength) {

            buffer.floatChannelData![channel][i] = 0.5 * Float(sin(2 * .pi * 440 * Double(i) / rate))
        }
    }
    try file.write(from: buffer)
}
