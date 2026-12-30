import AppKit
import Observation
import SwiftUI

/// Tracks the main window so its contents can be released while it is closed.
@MainActor
@Observable
final class MainWindowState {

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 MainWindowState")
        #endif
    }

    // MARK: - Public Properties
    @ObservationIgnored weak var window: NSWindow?
    var isContentLoaded = true
}

/// Reports the hosting window, and when it opens and closes.
struct WindowObserver: NSViewRepresentable {

    let state: MainWindowState

    func makeNSView(context: Context) -> WindowObservingView { WindowObservingView(state: self.state) }

    func updateNSView(_ view: WindowObservingView, context: Context) {}
}

final class WindowObservingView: NSView {

    // MARK: - Dependency
    private let state: MainWindowState

    // MARK: - Initializer
    init(state: MainWindowState) {

        self.state = state
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {

        fatalError("init(coder:) is not supported")
    }

    // MARK: - Life Cycle
    override func viewDidMoveToWindow() {

        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window = self.window else { return }
        self.state.window = window
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(self.windowWillClose),
                           name: NSWindow.willCloseNotification, object: window)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification] {

            center.addObserver(self, selector: #selector(self.windowDidShow), name: name, object: window)
        }
    }

    deinit {

        #if DEBUG
        print("🗑 WindowObservingView")
        #endif
    }

    // MARK: - Private Methods
    @objc private func windowWillClose() {

        self.state.isContentLoaded = false
    }

    @objc private func windowDidShow() {

        guard self.window?.isVisible == true, !self.state.isContentLoaded else { return }
        self.state.isContentLoaded = true
    }
}
