import CryptoKit
import Foundation

/// One downloadable model: `name` on disk, `name.gz` on the server.
public struct ModelFile: Sendable, Equatable {

    public let name: String
    /// SHA-256 of the `.gz` download, lowercase hex.
    public let gzipSHA256: String
    public let isRequired: Bool

    public init(name: String, gzipSHA256: String, isRequired: Bool = true) {

        self.name = name
        self.gzipSHA256 = gzipSHA256
        self.isRequired = isRequired
    }

    public static let englishPersian = "en-fa.tzf"
    public static let persian = "fa.tzf"
    public static let languageID = "tinylid.bin"
    public static let vad = "silero_vad.onnx"
    public static let paragraphs = "tinypar.tpar"

    public static let catalog: [ModelFile] = [
        ModelFile(name: Self.englishPersian, gzipSHA256: "026ec5da9f9eede7619f2c18e1fe2766a389dd6368f998572d2edc7cb9e36411"),
        ModelFile(name: Self.languageID, gzipSHA256: "3c5a84e8ef21c8245f07a9fe1f3ea2c0bf1366b2a2db7ecc26668d491ecf8e79"),
        ModelFile(name: Self.vad, gzipSHA256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"),
        ModelFile(name: Self.paragraphs, gzipSHA256: "e8b35212b43fd673de7fd86ced813fe44a2b126132a52b1c394d227e04917f4c"),
        ModelFile(name: Self.persian, gzipSHA256: "aaec798b1752cac92070a21f76ade1eb5773d118990345006f92891978a81514",
                  isRequired: false),
    ]
}

public struct DownloadProgress: Sendable, Equatable {

    public enum Phase: Sendable { case downloading, installing, installed }
    public let file: String
    /// 0-based position of `file` among the `fileCount` files being fetched.
    public let fileIndex: Int
    public let fileCount: Int
    public let phase: Phase
    public let bytesReceived: Int64
    /// Nil when the server does not say.
    public let totalBytes: Int64?
}

public enum ModelDownloadError: Error, Sendable, Equatable, LocalizedError {

    case http(Int)
    case checksumMismatch(String)

    public var errorDescription: String? {

        switch self {

        case .http(let code): "The model server answered with HTTP \(code)."

        case .checksumMismatch(let name): "The download of \(name) is corrupted."
        }
    }
}

/// Downloads, verifies and removes the model files.
public actor ModelManager {

    // MARK: - Initializer
    public init(directory: URL = ModelManager.defaultDirectory, baseURL: URL = ModelManager.defaultBaseURL,
                catalog: [ModelFile] = ModelFile.catalog, attempts: Int = 4, retryDelay: Duration = .seconds(1)) {

        self.directory = directory
        self.baseURL = baseURL
        self.catalog = catalog
        self.attempts = max(1, attempts)
        self.retryDelay = retryDelay
    }

    // MARK: - Private Properties
    private let baseURL: URL
    private let catalog: [ModelFile]
    private let attempts: Int
    private let retryDelay: Duration

    // MARK: - Public Properties
    /// The tinyasr commit of the submodule, so that library and model format always match.
    public static let pinnedCommit = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
    public static let defaultBaseURL = URL(string: "https://github.com/dkaraush/tinyasr/raw/\(ModelManager.pinnedCommit)/models/")!
    public static var defaultDirectory: URL {

        URL.applicationSupportDirectory.appending(path: "TinyDictate/models", directoryHint: .isDirectory)
    }
    public nonisolated let directory: URL

    // MARK: - Public Methods
    public nonisolated func isInstalled(_ name: String) -> Bool {

        FileManager.default.fileExists(atPath: self.directory.appending(path: name).path)
    }

    /// Required files not on disk yet.
    public func missingRequired() -> [ModelFile] {

        self.catalog.filter { $0.isRequired && !self.isInstalled($0.name) }
    }

    public var isReady: Bool { self.missingRequired().isEmpty }

    /// Fetches the files that are missing. Cancel the consuming task to cancel the download.
    public nonisolated func download(includeOptional: Bool = false) -> AsyncThrowingStream<DownloadProgress, Error> {

        AsyncThrowingStream { continuation in

            let task = Task {

                do {

                    try await self.fetch(includeOptional: includeOptional) { continuation.yield($0) }
                    continuation.finish()
                } catch {

                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Removes every model file, including leftovers of interrupted downloads.
    public func deleteAll() throws {

        if FileManager.default.fileExists(atPath: self.directory.path) {

            try FileManager.default.removeItem(at: self.directory)
        }
    }

    public func totalSizeOnDisk() -> Int64 {

        let files = (try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    // MARK: - Private Methods
    private func fetch(includeOptional: Bool, report: @escaping @Sendable (DownloadProgress) -> Void) async throws {

        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        let wanted = self.catalog.filter { ($0.isRequired || includeOptional) && !self.isInstalled($0.name) }
        for (index, file) in wanted.enumerated() {

            let progress: @Sendable (DownloadProgress.Phase, Int64, Int64?) -> Void = { phase, received, total in

                report(DownloadProgress(file: file.name, fileIndex: index, fileCount: wanted.count, phase: phase,
                                        bytesReceived: received, totalBytes: total))
            }
            var attempt = 1
            while true {

                do {

                    try await self.install(file, progress: progress)
                    break
                } catch {

                    try Task.checkCancellation()
                    if attempt >= self.attempts || error as? ModelDownloadError == .http(404) { throw error }
                    try await Task.sleep(for: self.retryDelay * (1 << (attempt - 1)))
                    attempt += 1
                }
            }
        }
    }

    private func install(_ file: ModelFile,
                         progress: @escaping @Sendable (DownloadProgress.Phase, Int64, Int64?) -> Void) async throws {

        let token = UUID().uuidString
        let archive = self.directory.appending(path: ".\(file.name).\(token).gz")
        let unpacked = self.directory.appending(path: ".\(file.name).\(token).partial")
        defer {

            try? FileManager.default.removeItem(at: archive)
            try? FileManager.default.removeItem(at: unpacked)
        }
        try await Downloader.download(self.baseURL.appending(path: "\(file.name).gz"), to: archive) {

            progress(.downloading, $0, $1)
        }
        let size = Int64((try archive.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0)
        progress(.installing, size, size)
        try await Self.unpack(archive, to: unpacked, expecting: file)
        guard rename(unpacked.path, self.directory.appending(path: file.name).path) == 0 else {

            throw CocoaError(.fileWriteUnknown)
        }
        progress(.installed, size, size)
    }

    private nonisolated static func unpack(_ archive: URL, to destination: URL, expecting file: ModelFile) async throws {

        var hash = SHA256()
        let handle = try FileHandle(forReadingFrom: archive)
        defer { try? handle.close() }
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {

            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        let hex = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard hex == file.gzipSHA256 else { throw ModelDownloadError.checksumMismatch(file.name) }
        try Gzip.decompress(archive, to: destination)
    }
}

private final class Downloader: NSObject, Sendable {

    // MARK: - Dependency
    private let progress: @Sendable (Int64, Int64?) -> Void

    // MARK: - Initializer
    private init(destination: URL, progress: @escaping @Sendable (Int64, Int64?) -> Void,
                 done: AsyncThrowingStream<Void, Error>.Continuation) {

        self.destination = destination
        self.progress = progress
        self.done = done
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 Downloader")
        #endif
    }

    // MARK: - Private Properties
    private let destination: URL
    private let done: AsyncThrowingStream<Void, Error>.Continuation

    // MARK: - Public Methods
    static func download(_ url: URL, to destination: URL,
                         progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws {

        let (stream, continuation) = AsyncThrowingStream<Void, Error>.makeStream()
        let delegate = Downloader(destination: destination, progress: progress, done: continuation)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.downloadTask(with: url).resume()
        for try await _ in stream {}
        try Task.checkCancellation()
    }
}

// MARK: - Dependency Injection
extension Downloader: URLSessionDownloadDelegate {

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {

        self.progress(totalBytesWritten, totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {

        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status != 200 {

            self.done.finish(throwing: ModelDownloadError.http(status))
            return
        }
        do {

            try FileManager.default.moveItem(at: location, to: self.destination)
        } catch {

            self.done.finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {

        self.done.finish(throwing: error)
    }
}
