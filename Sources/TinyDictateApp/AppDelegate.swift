import AppKit
import SwiftUI

/// Owns the status item, the popover, the windows and the main menu.
@MainActor
final class AppDelegate: NSObject {

    // MARK: - Dependency
    private let model: AppModel

    // MARK: - Initializer
    init(model: AppModel = AppModel()) {

        self.model = model
        super.init()
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 AppDelegate")
        #endif
    }

    // MARK: - Private Properties
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?

    // MARK: - Private Methods
    private func setupViews() {

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(self.togglePopover)
        self.statusItem = item
        if let button = item.button {

            button.addSubview(StatusDropView(frame: button.bounds) { [weak self] url in

                self?.showPopover()
                self?.model.transcribe(url)
            })
        }
        self.popover.behavior = .transient
        NSApp.mainMenu = self.makeMainMenu()
        self.updateStatusIcon()
    }

    private func bindingViewModel() {

        self.model.onPhaseChange = { [weak self] in self?.updateStatusIcon() }
        self.model.onShowSurface = { [weak self] surface in

            switch surface {

            case .popover: self?.showPopover()

            case .window: self?.showMainWindow()
            }
        }
    }

    private func updateStatusIcon() {

        let (symbol, label) = switch self.model.phase {

        case .idle: ("mic", "TinyDictate, idle")

        case .starting, .recording: ("record.circle.fill", "TinyDictate, recording")

        case .stopping, .transcribingFile: ("waveform", "TinyDictate, processing")
        }
        self.statusItem?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    }

    @objc private func togglePopover() {

        if self.popover.isShown {

            self.popover.performClose(nil)
        } else {

            self.showPopover()
        }
    }

    private func showPopover() {

        guard let button = self.statusItem?.button else { return }
        self.model.refreshHotkey()
        if self.popover.contentViewController == nil {

            let view = PopoverView(model: self.model, openWindow: { [weak self] in self?.showMainWindow() })
            self.popover.contentViewController = NSHostingController(rootView: view)
        }
        NSApp.activate(ignoringOtherApps: true)
        self.popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        self.popover.contentViewController?.view.window?.makeKey()
    }

    @objc private func showMainWindow() {

        self.popover.performClose(nil)
        if self.mainWindow == nil {

            let view = MainView(model: self.model, openSettings: { [weak self] in self?.showSettings() },
                                setPinned: { [weak self] in self?.mainWindow?.level = $0 ? .floating : .normal })
            let controller = NSHostingController(rootView: view)
            controller.sceneBridgingOptions = [.toolbars]
            let window = TranscriptWindow(contentViewController: controller)
            window.onCopy = { [weak self] in self?.model.copy() }
            window.title = "TinyDictate"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 760, height: 500))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("main")
            self.mainWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        self.mainWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showSettings() {

        self.popover.performClose(nil)
        self.model.models.refresh()
        self.model.refreshHotkey()
        if self.settingsWindow == nil {

            let view = SettingsView(model: self.model, applyDockPolicy: { [weak self] in self?.applyDockPolicy() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "TinyDictate Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func applyDockPolicy() {

        NSApp.setActivationPolicy(self.model.preferences.isShownInDock ? .regular : .accessory)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openFile() {

        self.showMainWindow()
        self.model.chooseFile()
    }

    @objc private func toggleRecording() {

        self.model.toggleRecording()
    }

    @objc private func saveTranscript() {

        self.model.save()
    }

    private func makeMainMenu() -> NSMenu {

        let menu = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {

            let submenu = NSMenu(title: title)
            submenu.items = items
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        func item(_ title: String, _ action: Selector, _ key: String, own: Bool = false) -> NSMenuItem {

            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            if own { item.target = self }
            return item
        }
        add("TinyDictate", [
            item("Settings…", #selector(self.showSettings), ",", own: true),
            .separator(),
            item("Hide TinyDictate", #selector(NSApplication.hide(_:)), "h"),
            item("Quit TinyDictate", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("File", [
            item("Start/Stop Recording", #selector(self.toggleRecording), "r", own: true),
            item("Transcribe Audio File…", #selector(self.openFile), "o", own: true),
            item("Save Transcript…", #selector(self.saveTranscript), "s", own: true),
            .separator(),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ])
        add("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "Z"),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        add("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Desktop Window", #selector(self.showMainWindow), "0", own: true),
        ])
        return menu
    }
}

// MARK: - Dependency Injection
extension AppDelegate: NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {

        NSApp.setActivationPolicy(self.model.preferences.isShownInDock ? .regular : .accessory)
        self.setupViews()
        self.bindingViewModel()
        self.model.refreshHotkey()
        if self.model.preferences.isShownInDock || !self.model.models.isReady { self.showMainWindow() }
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

extension AppDelegate: NSWindowDelegate {

    /// Closed windows are released to keep idle memory low.
    func windowWillClose(_ notification: Notification) {

        let window = notification.object as? NSWindow
        if window === self.mainWindow { self.mainWindow = nil }
        if window === self.settingsWindow { self.settingsWindow = nil }
    }
}
