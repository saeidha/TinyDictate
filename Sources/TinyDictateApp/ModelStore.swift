import Foundation
import Observation
import TinyDictateCore

/// Which model files are installed, and the download that fetches the rest.
@MainActor
@Observable
final class ModelStore {

    // MARK: - Initializer
    init(manager: ModelManager = ModelManager()) {

        self.manager = manager
        self.refresh()
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 ModelStore")
        #endif
    }

    // MARK: - Private Properties
    private let manager: ModelManager
    private var task: Task<Void, Never>?

    // MARK: - Public Properties
    private(set) var isReady = false
    private(set) var isPersianInstalled = false
    private(set) var isDownloading = false
    private(set) var sizeOnDisk: Int64 = 0
    private(set) var errorMessage: String?
    /// Files of the current or last download, in order.
    private(set) var files: [String] = []
    /// 0...1 per file name.
    private(set) var progress: [String: Double] = [:]
    var directory: URL { self.manager.directory }

    // MARK: - Public Methods
    func download(includePersian: Bool) {

        guard !self.isDownloading else { return }
        self.isDownloading = true
        self.errorMessage = nil
        self.progress = [:]
        self.files = ModelFile.catalog
            .filter { ($0.isRequired || includePersian) && !self.manager.isInstalled($0.name) }
            .map(\.name)
        self.task = Task {

            do {

                for try await update in self.manager.download(includeOptional: includePersian) {

                    self.apply(update)
                }
            } catch {

                if !Task.isCancelled { self.errorMessage = error.localizedDescription }
            }
            self.isDownloading = false
            self.refresh()
        }
    }

    func cancel() {

        self.task?.cancel()
    }

    func deleteAll() async {

        do {

            try await self.manager.deleteAll()
            self.errorMessage = nil
        } catch {

            self.errorMessage = error.localizedDescription
        }
        self.files = []
        self.refresh()
    }

    func refresh() {

        self.isReady = ModelFile.catalog.filter(\.isRequired).allSatisfy { self.manager.isInstalled($0.name) }
        self.isPersianInstalled = self.manager.isInstalled(ModelFile.persian)
        Task { self.sizeOnDisk = await self.manager.totalSizeOnDisk() }
    }

    // MARK: - Private Methods
    private func apply(_ update: DownloadProgress) {

        let fraction: Double = switch update.phase {

        case .installed: 1

        case .installing: 0.99

        case .downloading: update.totalBytes.map { 0.98 * Double(update.bytesReceived) / Double($0) } ?? 0
        }
        guard update.phase != .downloading || fraction - (self.progress[update.file] ?? 0) >= 0.01 else { return }
        self.progress[update.file] = fraction
    }
}
