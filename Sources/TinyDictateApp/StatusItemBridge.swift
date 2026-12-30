import AppKit

/// `MenuBarExtra` does not expose its button, which is needed to accept file drops and to place the quick panel.
/// This looks it up in the app's own windows, so every use has to cope with it not being found.
@MainActor
enum StatusItemBridge {

    static var iconFrame: NSRect? { Self.button()?.window?.frame }

    static func acceptFileDrops(_ onDrop: @escaping (URL) -> Void) {

        guard let button = Self.button() else { return }
        button.addSubview(StatusDropView(frame: button.bounds, onDrop: onDrop))
    }

    private static func button() -> NSStatusBarButton? {

        NSApp.windows.lazy
            .filter { $0.className.contains("NSStatusBarWindow") }
            .compactMap { $0.contentView.flatMap(Self.button(in:)) }
            .first
    }

    private static func button(in view: NSView) -> NSStatusBarButton? {

        if let button = view as? NSStatusBarButton { return button }
        return view.subviews.lazy.compactMap(Self.button(in:)).first
    }
}
