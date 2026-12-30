import Foundation
import Observation

struct HistoryEntry: Codable, Identifiable, Equatable {

    var id = UUID()
    var date = Date()
    let text: String
}

@MainActor
@Observable
final class HistoryStore {

    // MARK: - Initializer
    init(file: URL = URL.applicationSupportDirectory.appending(path: "TinyDictate/history.json")) {

        self.file = file
        let data = try? Data(contentsOf: file)
        self.entries = data.flatMap { try? JSONDecoder().decode([HistoryEntry].self, from: $0) } ?? []
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 HistoryStore")
        #endif
    }

    // MARK: - Private Properties
    private static let capacity = 50
    private let file: URL

    // MARK: - Public Properties
    private(set) var entries: [HistoryEntry]

    // MARK: - Public Methods
    func add(_ text: String) {

        self.entries = Array(([HistoryEntry(text: text)] + self.entries).prefix(Self.capacity))
        self.save()
    }

    func clear() {

        self.entries = []
        self.save()
    }

    // MARK: - Private Methods
    private func save() {

        try? FileManager.default.createDirectory(at: self.file.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? JSONEncoder().encode(self.entries).write(to: self.file, options: .atomic)
    }
}
