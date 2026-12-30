import AppKit
import SwiftUI

@main
struct TinyDictateApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {

        Window("TinyDictate", id: AppDelegate.mainWindowID) {

            MainWindowRoot(state: self.appDelegate.mainWindow)
                .environment(self.appDelegate.model)
                .darkAppearance()
        }
        .defaultSize(width: 760, height: 500)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { AppCommands(model: self.appDelegate.model, showMainWindow: self.appDelegate.showMainWindow) }

        Settings {

            SettingsView()
                .environment(self.appDelegate.model)
                .darkAppearance()
        }

        MenuBarExtra {

            PopoverView(showMainWindow: self.appDelegate.showMainWindow)
                .environment(self.appDelegate.model)
                .darkAppearance()
        } label: {

            MenuBarLabel(model: self.appDelegate.model, onAppear: self.appDelegate.register)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The one view that exists for the whole life of the app, so it hands `openWindow` to the delegate.
private struct MenuBarLabel: View {

    let model: AppModel
    let onAppear: (OpenWindowAction) -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {

        Image(systemName: self.symbol.name)
            .accessibilityLabel(self.symbol.label)
            .accessibilityIdentifier("menuBar.statusIcon")
            .onAppear { self.onAppear(self.openWindow) }
    }

    private var symbol: (name: String, label: String) {

        switch self.model.phase {

        case .idle: ("mic", "TinyDictate, idle")

        case .starting, .recording: ("record.circle.fill", "TinyDictate, recording")

        case .stopping, .transcribingFile: ("waveform", "TinyDictate, processing")
        }
    }
}

private struct AppCommands: Commands {

    let model: AppModel
    let showMainWindow: () -> Void

    var body: some Commands {

        CommandGroup(replacing: .newItem) {

            Button("Start/Stop Recording") { self.model.toggleRecording() }
                .keyboardShortcut("r")
            Button("Transcribe Audio File…") {

                self.showMainWindow()
                self.model.chooseFile()
            }
            .keyboardShortcut("o")
            Button("Save Transcript…") { self.model.save() }
                .keyboardShortcut("s")
        }
        CommandGroup(replacing: .singleWindowList) {

            Button("Desktop Window", action: self.showMainWindow)
                .keyboardShortcut("0")
        }
    }
}
