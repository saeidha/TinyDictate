import AppKit

/// Makes Cmd-C copy the transcript when nothing in the responder chain has its own copy.
final class TranscriptWindow: NSWindow {

    // MARK: - Dependency
    var onCopy: (() -> Void)?

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 TranscriptWindow")
        #endif
    }

    // MARK: - Public Methods
    @objc func copy(_ sender: Any?) {

        self.onCopy?()
    }
}
