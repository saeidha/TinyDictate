import AppKit
import SwiftUI

/// What SwiftUI's scenes cannot do: activation policy, the global hotkey, reopen, and the status item.
@MainActor
final class AppDelegate: NSObject {

    // MARK: - Dependency
    let model: AppModel

    // MARK: - Initializer
    init(model: AppModel) {

        self.model = model
        super.init()
    }

    override convenience init() {

        self.init(model: AppModel())
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 AppDelegate")
        #endif
    }

    // MARK: - Private Properties
    private var openWindow: OpenWindowAction?
    private var quickPanel: QuickPanel?

    // MARK: - Public Properties
    static let mainWindowID = "main"
    let mainWindow = MainWindowState()

    // MARK: - Public Methods
    func register(_ openWindow: OpenWindowAction) {

        self.openWindow = openWindow
    }

    func showMainWindow() {

        self.quickPanel?.close()
        self.mainWindow.isContentLoaded = true
        NSApp.activate(ignoringOtherApps: true)
        self.openWindow?(id: Self.mainWindowID)
    }

    /// Cmd-C in the main window copies the transcript when nothing else in the responder chain has its own copy.
    @objc func copy(_ sender: Any?) {

        guard NSApp.keyWindow === self.mainWindow.window else { return }
        self.model.copy()
    }

    // MARK: - Private Methods
    private func bindingViewModel() {

        self.model.onShowSurface = { [weak self] surface in

            switch surface {

            case .popover: self?.showQuickPanel()

            case .window: self?.showMainWindow()
            }
        }
    }

    private func showQuickPanel() {

        if self.quickPanel == nil {

            let view = PopoverView(showMainWindow: { [weak self] in self?.showMainWindow() })
                .environment(self.model)
            let panel = QuickPanel(content: view)
            panel.onClose = { [weak self] in self?.quickPanel = nil }
            self.quickPanel = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        self.quickPanel?.show(below: StatusItemBridge.iconFrame)
    }

    private func finishLaunching() {

        StatusItemBridge.acceptFileDrops { [weak self] url in

            self?.showQuickPanel()
            self?.model.transcribe(url)
        }
        // SwiftUI opens the `Window` scene by itself; a menu-bar-only launch closes it again.
        if self.model.preferences.isShownInDock || !self.model.models.isReady {

            self.showMainWindow()
        } else {

            self.mainWindow.window?.close()
        }
    }
}

// MARK: - Dependency Injection
extension AppDelegate: NSApplicationDelegate {

    func applicationWillFinishLaunching(_ notification: Notification) {

        NSApp.appearance = NSAppearance(named: .darkAqua)
        DockPolicy.apply(isShownInDock: self.model.preferences.isShownInDock)
        self.bindingViewModel()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {

        self.model.refreshHotkey()
        // The scenes are installed after this returns.
        Task { self.finishLaunching() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {

        self.model.refreshHotkey()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {

        self.showMainWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {

        false
    }
}
