import Foundation

/// A language the recognizer can be asked for.
public enum SpeechLanguage: String, Sendable, CaseIterable, Codable {

    case english = "en"
    case persian = "fa"
}

/// What the user picked: detect the language, or force one.
public enum LanguageMode: String, Sendable, CaseIterable, Codable {

    case auto, english, persian

    var fixed: SpeechLanguage? {

        switch self {

        case .auto: nil

        case .english: .english

        case .persian: .persian
        }
    }
}

public struct LanguageDetection: Sendable, Equatable {

    public let language: SpeechLanguage
    /// Probability among English and Persian, 0...1.
    public let probability: Float
}

/// The text so far. Display `committed + partial` (`partial` carries its own leading space).
public struct TranscriptSnapshot: Sendable, Equatable {

    /// Final words (may still be replaced as a whole when the session finishes).
    public var committed = ""
    /// Words that may still change.
    public var partial = ""
    /// Nil while auto mode is still listening to decide.
    public var language: SpeechLanguage?
    public var text: String { self.committed + self.partial }

    public init(committed: String = "", partial: String = "", language: SpeechLanguage? = nil) {

        self.committed = committed
        self.partial = partial
        self.language = language
    }
}

public enum TinyASRError: Error, Sendable, Equatable, LocalizedError {

    case modelMissing(String)
    case loadFailed(String)
    case recognitionFailed(String)
    case unknownSession

    public var errorDescription: String? {

        switch self {

        case .modelMissing(let name): "Model file \(name) is not downloaded."

        case .loadFailed(let reason): "Could not load the speech model: \(reason)"

        case .recognitionFailed(let reason): "Recognition failed: \(reason)"

        case .unknownSession: "The recording session no longer exists."
        }
    }
}

public enum TextDirection {

    /// True when the first letter of `text` belongs to a right-to-left script (Arabic, Persian, Hebrew, ...).
    public static func isRightToLeft(_ text: String) -> Bool {

        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {

            switch scalar.value {

            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
                return true

            default:
                return false
            }
        }
        return false
    }
}
