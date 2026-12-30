import SwiftUI
import TinyDictateCore

/// Holds the main view only while the window is open, so a closed window costs almost nothing.
struct MainWindowRoot: View {

    let state: MainWindowState

    var body: some View {

        Group {

            if self.state.isContentLoaded {

                MainView(window: self.state)
            } else {

                Color.clear
            }
        }
        .frame(minWidth: 640, minHeight: 380)
        .background(WindowObserver(state: self.state))
    }
}

private struct MainView: View {

    let window: MainWindowState
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var isPinned = false
    @State private var isHistoryShown = false
    @State private var isDropTargeted = false

    var body: some View {

        Group {

            if self.model.models.isReady {

                self.content
            } else {

                OnboardingView(models: self.model.models)
            }
        }
        .background { Theme.Palette.background.ignoresSafeArea() }
        .toolbar { self.toolbar }
        .toolbarBackground(.ultraThinMaterial, for: .windowToolbar)
        .onAppear { self.applyPin() }
    }

    private var content: some View {

        HStack(spacing: 0) {

            if self.isHistoryShown {

                HistoryView().frame(width: 220)
                Hairline(axis: .vertical)
            }
            VStack(spacing: 0) {

                StatusView()
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.top, Theme.Spacing.s)
                self.editor
                Hairline()
                self.actionBar
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.s)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in

            guard let url = urls.first(where: \.isFileURL) else { return false }
            self.model.transcribe(url)
            return true
        } isTargeted: {

            self.isDropTargeted = $0
        }
        .overlay {

            if self.isDropTargeted {

                RoundedRectangle(cornerRadius: Theme.Radius.zone)
                    .strokeBorder(Theme.Palette.accent, style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .padding(Theme.Spacing.xs)
                    .allowsHitTesting(false)
            }
        }
    }

    private var editor: some View {

        @Bindable var model = self.model
        return TranscriptEditor(text: $model.transcript, isEditable: !self.model.isBusy,
                                onFileDrop: { self.model.transcribe($0) })
            .accessibilityIdentifier("main.transcript.editor")
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.xs)
            .overlay {

                if self.model.transcript.isEmpty && !self.model.isBusy {

                    DropZone(title: "Drop an audio file here", hint: "Or press Record, or just type.")
                }
            }
    }

    private var actionBar: some View {

        HStack(spacing: Theme.Spacing.xxs) {

            CopyButton(identifier: "main.actionBar.copyButton")
            Button("Clear", systemImage: "trash") { self.model.clear() }
                .disabled(self.model.isBusy || self.model.transcript.isEmpty)
                .accessibilityIdentifier("main.actionBar.clearButton")
            Button("Save as .txt…", systemImage: "square.and.arrow.down") { self.model.save() }
                .disabled(self.model.transcript.isEmpty)
                .accessibilityIdentifier("main.actionBar.saveButton")
            Spacer(minLength: Theme.Spacing.xs)
            if let language = self.model.detectedLanguage {

                Text(language == .persian ? "Detected: Persian" : "Detected: English")
                    .font(.caption)
                    .foregroundStyle(Theme.Palette.accent)
                    .padding(.horizontal, Theme.Spacing.xs)
                    .padding(.vertical, 2)
                    .overlay { Capsule().strokeBorder(Theme.Palette.accent.opacity(0.4), lineWidth: 1) }
                    .accessibilityIdentifier("main.actionBar.detectedLanguage")
            }
            Text("\(self.model.transcript.split(whereSeparator: \.isWhitespace).count) words · "
                 + "\(self.model.transcript.count) characters")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityIdentifier("main.actionBar.counts")
        }
        .buttonStyle(QuietButtonStyle())
        .lineLimit(1)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {

        ToolbarItem(placement: .navigation) {

            Toggle("History", systemImage: "sidebar.left", isOn: self.$isHistoryShown)
                .help("Show history")
                .disabled(!self.model.models.isReady)
                .accessibilityIdentifier("main.toolbar.historyToggle")
        }
        ToolbarItem(placement: .principal) {

            LanguagePill(preferences: self.model.preferences, identifierPrefix: "main.toolbar", isOutlined: false)
                .disabled(self.model.isBusy)
        }
        ToolbarItemGroup(placement: .primaryAction) {

            Button {

                self.model.toggleRecording()
            } label: {

                Label(self.model.isLive ? "Stop" : "Record", systemImage: self.model.isLive ? "stop.fill" : "mic.fill")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(AccentButtonStyle())
            .disabled(!self.model.canToggleRecording || !self.model.models.isReady)
            .help("Start or stop dictation (⌘R)")
            .accessibilityIdentifier("main.toolbar.recordButton")
            Button("Open File", systemImage: "doc.badge.plus") { self.model.chooseFile() }
                .disabled(self.model.isBusy || !self.model.models.isReady)
                .help("Transcribe an audio file (⌘O)")
                .accessibilityIdentifier("main.toolbar.openFileButton")
            Toggle("Pin", systemImage: self.isPinned ? "pin.fill" : "pin", isOn: self.$isPinned)
                .help("Float on top")
                .onChange(of: self.isPinned) { self.applyPin() }
                .accessibilityIdentifier("main.toolbar.pinToggle")
            Button("Settings", systemImage: "gearshape") {

                NSApp.activate(ignoringOtherApps: true)
                self.openSettings()
            }
            .help("Settings (⌘,)")
            .accessibilityIdentifier("main.toolbar.settingsButton")
        }
    }

    private func applyPin() {

        self.window.window?.level = self.isPinned ? .floating : .normal
    }
}
