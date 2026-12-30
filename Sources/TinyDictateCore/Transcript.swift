import Foundation

struct Word: Decodable, Equatable, Sendable {
    var text: String
    var join: Bool?
}

private struct Event: Decodable {
    var type: String
    var words: [Word]?
    var open: [Word]?
    var tail: [Word]?
}

/// Turns the library's event JSON into committed and partial text.
struct TranscriptAssembler: Sendable {
    private(set) var committed: [Word] = []
    private(set) var partial: [Word] = []

    mutating func apply(json: String) throws {
        for event in try JSONDecoder().decode([Event].self, from: Data(json.utf8)) {
            switch event.type {
            case "commit":
                committed += event.words ?? []
            case "replace":
                committed = event.words ?? []
                partial = []
            case "partial":
                partial = (event.open ?? []) + (event.tail ?? [])
            default:
                break
            }
        }
    }

    /// Appends the words of a `tinyasr_file_next` result.
    mutating func append(wordsJSON: String) throws {
        committed += try JSONDecoder().decode([Word].self, from: Data(wordsJSON.utf8))
    }

    /// Drops anything still tentative (after `finish`).
    mutating func clearPartial() { partial = [] }

    func snapshot(language: SpeechLanguage?) -> TranscriptSnapshot {
        let done = Self.render(committed, after: "")
        return TranscriptSnapshot(committed: done, partial: Self.render(partial, after: done), language: language)
    }

    /// Words are separated by a space unless `join` (which paragraph breaks and the word after them have).
    static func render(_ words: [Word], after prefix: String) -> String {
        var out = ""
        var empty = prefix.isEmpty
        for word in words where !word.text.isEmpty {
            if !empty && word.join != true { out += " " }
            out += word.text
            empty = false
        }
        return out
    }
}
