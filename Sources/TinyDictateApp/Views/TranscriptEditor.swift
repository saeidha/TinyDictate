import AppKit
import SwiftUI
import TinyDictateCore

/// An `NSTextView` that lays out each paragraph in the direction of its own script.
struct TranscriptEditor: NSViewRepresentable {

    @Binding var text: String
    var isEditable = true
    var onFileDrop: (URL) -> Void = { _ in }

    func makeNSView(context: Context) -> NSScrollView {

        let view = TranscriptTextView(frame: .zero)
        view.isRichText = false
        view.allowsUndo = true
        view.font = .systemFont(ofSize: NSFont.systemFontSize + 2)
        view.textColor = .textColor
        view.insertionPointColor = NSColor(Theme.Palette.accent)
        view.selectedTextAttributes = [.backgroundColor: NSColor(Theme.Palette.accent).withAlphaComponent(0.3)]
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 6, height: 8)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.textContainer?.widthTracksTextView = true
        view.delegate = context.coordinator
        view.setAccessibilityLabel("Transcript")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {

        guard let view = scroll.documentView as? TranscriptTextView else { return }
        context.coordinator.parent = self
        view.isEditable = self.isEditable
        view.isSelectable = true
        view.onFileDrop = self.onFileDrop
        guard view.string != self.text else { return }
        view.string = self.text
        view.undoManager?.removeAllActions()
        view.applyDirection()
        if !self.isEditable { view.scrollToEndOfDocument(nil) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {

        var parent: TranscriptEditor

        init(parent: TranscriptEditor) {

            self.parent = parent
        }

        deinit {

            #if DEBUG
            print("🗑 TranscriptEditor.Coordinator")
            #endif
        }

        func textDidChange(_ notification: Notification) {

            guard let view = notification.object as? TranscriptTextView else { return }
            view.applyDirection()
            self.parent.text = view.string
        }
    }
}

private final class TranscriptTextView: NSTextView {

    // MARK: - Dependency
    var onFileDrop: ((URL) -> Void)?

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 TranscriptTextView")
        #endif
    }

    // MARK: - Public Properties
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + [.fileURL] }

    // MARK: - Public Methods
    func applyDirection() {

        guard let storage = self.textStorage else { return }
        let string = storage.string as NSString
        var location = 0
        var style = Self.style(for: "")
        while location < string.length {

            let range = string.paragraphRange(for: NSRange(location: location, length: 0))
            style = Self.style(for: string.substring(with: range))
            storage.addAttribute(.paragraphStyle, value: style, range: range)
            location = NSMaxRange(range)
        }
        self.typingAttributes[.paragraphStyle] = style
    }

    /// With no selection, Copy takes the whole transcript.
    override func copy(_ sender: Any?) {

        guard self.selectedRange().length == 0 else { return super.copy(sender) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(self.string, forType: .string)
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {

        if item.action == #selector(self.copy(_:)) { return !self.string.isEmpty }
        return super.validateUserInterfaceItem(item)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {

        FileDrop.url(in: sender) == nil ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {

        FileDrop.url(in: sender) == nil ? super.draggingUpdated(sender) : .copy
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {

        FileDrop.url(in: sender) == nil ? super.prepareForDragOperation(sender) : true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {

        guard let url = FileDrop.url(in: sender) else { return super.performDragOperation(sender) }
        self.onFileDrop?(url)
        return true
    }

    // MARK: - Private Methods
    private static func style(for paragraph: String) -> NSParagraphStyle {

        let isRightToLeft = TextDirection.isRightToLeft(paragraph)
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = isRightToLeft ? .rightToLeft : .leftToRight
        style.alignment = isRightToLeft ? .right : .left
        style.lineSpacing = 3
        return style
    }

}
