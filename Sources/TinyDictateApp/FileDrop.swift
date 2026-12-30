import AppKit

@MainActor
enum FileDrop {

    static func url(in info: any NSDraggingInfo) -> URL? {

        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)?.first as? URL
    }
}

/// Lies over the status item so a file can be dropped on it; clicks go through to the button.
final class StatusDropView: NSView {

    // MARK: - Dependency
    private let onDrop: (URL) -> Void

    // MARK: - Initializer
    init(frame: NSRect, onDrop: @escaping (URL) -> Void) {

        self.onDrop = onDrop
        super.init(frame: frame)
        self.autoresizingMask = [.width, .height]
        self.registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {

        fatalError("init(coder:) is not supported")
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 StatusDropView")
        #endif
    }

    // MARK: - Public Methods
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {

        FileDrop.url(in: sender) == nil ? [] : .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {

        guard let url = FileDrop.url(in: sender) else { return false }
        self.onDrop(url)
        return true
    }
}
