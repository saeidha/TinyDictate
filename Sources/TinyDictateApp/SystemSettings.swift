import AppKit

enum SystemSettings {

    enum Pane: String {

        case microphone = "com.apple.preference.security?Privacy_Microphone"
        case inputMonitoring = "com.apple.preference.security?Privacy_ListenEvent"
        case keyboard = "com.apple.Keyboard-Settings.extension"
    }

    static func open(_ pane: Pane) {

        guard let url = URL(string: "x-apple.systempreferences:\(pane.rawValue)") else { return }
        NSWorkspace.shared.open(url)
    }
}
