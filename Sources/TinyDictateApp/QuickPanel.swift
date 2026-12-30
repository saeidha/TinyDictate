import AppKit
import SwiftUI

/// The popover content in a floating panel under the menu bar. `MenuBarExtra` cannot be opened from code, so the
/// hotkey and a drop on the menu bar icon show this instead. It closes, and is released, when it loses focus.
final class QuickPanel: NSPanel {

    // MARK: - Dependency
    var onClose: (() -> Void)?

    // MARK: - Initializer
    init(content: some View) {

        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let controller = NSHostingController(rootView: content
            .background(.ultraThinMaterial, in: .rect(cornerRadius: Theme.Radius.zone))
            .overlay {

                RoundedRectangle(cornerRadius: Theme.Radius.zone).strokeBorder(Theme.Palette.stroke, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .darkAppearance())
        controller.sizingOptions = .preferredContentSize
        self.contentViewController = controller
        self.level = .popUpMenu
        self.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isReleasedWhenClosed = false
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 QuickPanel")
        #endif
    }

    // MARK: - Public Properties
    override var canBecomeKey: Bool { true }

    // MARK: - Public Methods

    /// `anchor` is the menu bar icon's frame; without one the panel goes to the top right of the main screen.
    func show(below anchor: NSRect?) {

        guard let screen = NSScreen.screens.first(where: { anchor.map($0.frame.intersects) ?? false }) ?? NSScreen.main
        else { return }
        self.layoutIfNeeded()
        let size = self.contentViewController?.view.fittingSize ?? self.frame.size
        let visible = screen.visibleFrame
        let inset = Theme.Spacing.xs
        let preferredX = anchor.map { $0.midX - size.width / 2 } ?? visible.maxX
        let x = max(visible.minX + inset, min(preferredX, visible.maxX - size.width - inset))
        self.setContentSize(size)
        self.setFrameTopLeftPoint(NSPoint(x: x, y: visible.maxY - Theme.Spacing.xxs))
        self.makeKeyAndOrderFront(nil)
    }

    override func resignKey() {

        super.resignKey()
        self.close()
    }

    override func cancelOperation(_ sender: Any?) {

        self.close()
    }

    override func close() {

        super.close()
        let onClose = self.onClose
        self.onClose = nil
        onClose?()
    }
}
