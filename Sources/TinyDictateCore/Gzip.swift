import Foundation
import zlib

public struct GzipError: Error, Sendable, LocalizedError {
    public let reason: String
    public var errorDescription: String? { "Decompression failed: \(reason)" }
}

enum Gzip {
    /// Streams `source` (.gz) into `destination`; zlib checks the header, CRC and length.
    static func decompress(_ source: URL, to destination: URL) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw GzipError(reason: "cannot create \(destination.lastPathComponent)")
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        var stream = z_stream()
        // 15 window bits + 16: expect a gzip wrapper.
        guard inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw GzipError(reason: "cannot start zlib")
        }
        defer { inflateEnd(&stream) }

        var buffer = [UInt8](repeating: 0, count: 1 << 18)
        var status = Z_OK
        while var chunk = try input.read(upToCount: 1 << 16), !chunk.isEmpty {
            try Task.checkCancellation()
            try chunk.withUnsafeMutableBytes { raw in
                stream.next_in = raw.bindMemory(to: UInt8.self).baseAddress
                stream.avail_in = uInt(raw.count)
                repeat {
                    if status == Z_STREAM_END {
                        guard stream.avail_in > 0 else { break }
                        inflateReset(&stream) // concatenated member
                    }
                    let produced = buffer.withUnsafeMutableBufferPointer { out -> Int in
                        stream.next_out = out.baseAddress
                        stream.avail_out = uInt(out.count)
                        status = inflate(&stream, Z_NO_FLUSH)
                        return out.count - Int(stream.avail_out)
                    }
                    guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR else {
                        throw GzipError(reason: stream.msg.map { String(cString: $0) } ?? "corrupt data")
                    }
                    try output.write(contentsOf: buffer[0..<produced])
                } while stream.avail_in > 0 || stream.avail_out == 0
            }
        }
        guard status == Z_STREAM_END else { throw GzipError(reason: "truncated file") }
    }
}
