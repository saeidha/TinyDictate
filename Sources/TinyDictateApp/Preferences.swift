import Foundation
import Observation
import TinyDictateCore

enum HotkeySurface: String, CaseIterable {

    case popover, window

    var title: String {

        switch self {

        case .popover: "Menu Bar Popover"

        case .window: "Desktop Window"
        }
    }
}

@MainActor
@Observable
final class Preferences {

    // MARK: - Initializer
    init(defaults: UserDefaults = .standard) {

        self.defaults = defaults
        defaults.register(defaults: ["showInDock": true, "idleUnload": true, "hotkeyEnabled": true])
        self.languageMode = defaults.string(forKey: "languageMode").flatMap(LanguageMode.init) ?? .auto
        self.isAutoCopyEnabled = defaults.bool(forKey: "autoCopy")
        self.isShownInDock = defaults.bool(forKey: "showInDock")
        self.isIdleUnloadEnabled = defaults.bool(forKey: "idleUnload")
        self.isHotkeyEnabled = defaults.bool(forKey: "hotkeyEnabled")
        self.hotkeySurface = defaults.string(forKey: "hotkeySurface").flatMap(HotkeySurface.init) ?? .popover
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 Preferences")
        #endif
    }

    // MARK: - Private Properties
    private let defaults: UserDefaults

    // MARK: - Public Properties
    var languageMode: LanguageMode {

        didSet { self.defaults.set(self.languageMode.rawValue, forKey: "languageMode") }
    }

    var isAutoCopyEnabled: Bool {

        didSet { self.defaults.set(self.isAutoCopyEnabled, forKey: "autoCopy") }
    }

    var isShownInDock: Bool {

        didSet { self.defaults.set(self.isShownInDock, forKey: "showInDock") }
    }

    var isIdleUnloadEnabled: Bool {

        didSet { self.defaults.set(self.isIdleUnloadEnabled, forKey: "idleUnload") }
    }

    var isHotkeyEnabled: Bool {

        didSet { self.defaults.set(self.isHotkeyEnabled, forKey: "hotkeyEnabled") }
    }

    var hotkeySurface: HotkeySurface {

        didSet { self.defaults.set(self.hotkeySurface.rawValue, forKey: "hotkeySurface") }
    }
}
