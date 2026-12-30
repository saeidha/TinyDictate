import SwiftUI

struct SettingsView: View {

    let model: AppModel
    let applyDockPolicy: () -> Void
    @State private var isClearConfirmationShown = false

    var body: some View {

        @Bindable var preferences = self.model.preferences
        Form {

            Section("General") {

                Toggle("Copy transcript automatically when finished", isOn: $preferences.isAutoCopyEnabled)
                Toggle("Show in Dock", isOn: $preferences.isShownInDock)
                    .onChange(of: preferences.isShownInDock) { self.applyDockPolicy() }
                Toggle("Unload models after 5 idle minutes", isOn: $preferences.isIdleUnloadEnabled)
                    .onChange(of: preferences.isIdleUnloadEnabled) { self.model.applyIdleUnload() }
            }
            self.hotkeySection
            self.modelSection
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 600)
    }

    private var hotkeySection: some View {

        @Bindable var preferences = self.model.preferences
        return Section("Global Hotkey") {

            Toggle("Double-tap Fn (Globe) to start and stop dictation", isOn: $preferences.isHotkeyEnabled)
                .onChange(of: preferences.isHotkeyEnabled) { self.model.refreshHotkey() }
            Picker("Opens", selection: $preferences.hotkeySurface) {

                ForEach(HotkeySurface.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            LabeledContent("Status") { self.hotkeyStatus }
            if !self.model.hotkey.isGranted {

                Button("Grant Permission (Open System Settings)") { self.model.hotkey.requestPermission() }
                Text("Allow TinyDictate under Privacy & Security > Input Monitoring (or Accessibility). "
                     + "If the status does not change, quit and reopen TinyDictate.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Tip: in System Settings > Keyboard, set “Press 🌐 key to” to “Do Nothing” and check that the "
                 + "Dictation shortcut does not use Fn.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Open Keyboard Settings") { SystemSettings.open(.keyboard) }
        }
    }

    @ViewBuilder private var hotkeyStatus: some View {

        if !self.model.hotkey.isGranted {

            Label("Permission needed", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        } else if self.model.hotkey.isListening {

            Label("Active", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else if self.model.preferences.isHotkeyEnabled {

            Label("Could not start. Quit and reopen TinyDictate.", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
        } else {

            Text("Off")
        }
    }

    private var modelSection: some View {

        let models = self.model.models
        return Section("Models") {

            LabeledContent("Location") {

                Text(models.directory.path(percentEncoded: false))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            LabeledContent("Size", value: models.sizeOnDisk.formatted(.byteCount(style: .file)))
            DownloadProgressList(models: models)
            if let message = models.errorMessage {

                Text(message).foregroundStyle(.red)
            }
            HStack {

                Button("Reveal in Finder") { self.reveal() }
                if models.isDownloading {

                    Button("Cancel Download") { models.cancel() }
                } else {

                    Button("Re-download") { self.model.resetModels(shouldDownload: true) }
                        .disabled(self.model.isBusy)
                    Button("Clear Cache…") { self.isClearConfirmationShown = true }
                        .disabled(self.model.isBusy || models.sizeOnDisk == 0)
                }
            }
            if models.isReady && !models.isPersianInstalled && !models.isDownloading {

                Button("Download Persian Model (optional)") { models.download(includePersian: true) }
            }
        }
        .confirmationDialog("Delete all downloaded models?", isPresented: self.$isClearConfirmationShown) {

            Button("Delete Models", role: .destructive) { self.model.resetModels(shouldDownload: false) }
        }
    }

    private func reveal() {

        let directory = self.model.models.directory
        let exists = FileManager.default.fileExists(atPath: directory.path)
        let target = exists ? directory : URL.applicationSupportDirectory
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}
