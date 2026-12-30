import SwiftUI

struct PopoverView: View {

    let showMainWindow: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {

        VStack(alignment: .leading, spacing: Theme.Spacing.s) {

            if self.model.models.isReady {

                self.controls
            } else {

                Text("Speech models need to be downloaded first.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Set Up…", action: self.showMainWindow)
                    .buttonStyle(AccentButtonStyle())
                    .accessibilityIdentifier("popover.setUpButton")
            }
            Hairline()
            HStack {

                Button("Open Desktop Window", action: self.showMainWindow)
                    .accessibilityIdentifier("popover.openWindowButton")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .accessibilityIdentifier("popover.quitButton")
            }
            .buttonStyle(QuietButtonStyle())
            .padding(.horizontal, -Theme.Spacing.xs)
        }
        .padding(Theme.Spacing.m)
        .frame(width: 340)
        .onAppear { self.model.refreshHotkey() }
        .dropDestination(for: URL.self) { urls, _ in

            guard let url = urls.first(where: \.isFileURL) else { return false }
            self.model.transcribe(url)
            return true
        }
    }

    @ViewBuilder private var controls: some View {

        @Bindable var model = self.model
        HStack {

            LanguagePill(preferences: self.model.preferences, identifierPrefix: "popover")
                .disabled(self.model.isBusy)
            Spacer()
            Button {

                self.model.toggleRecording()
            } label: {

                Label(self.model.isLive ? "Stop" : "Record", systemImage: self.model.isLive ? "stop.fill" : "mic.fill")
            }
            .buttonStyle(AccentButtonStyle())
            .keyboardShortcut("r")
            .help("Start or stop live dictation (⌘R)")
            .disabled(!self.model.canToggleRecording)
            .accessibilityIdentifier("popover.recordButton")
        }
        StatusView()
        TranscriptEditor(text: $model.transcript, isEditable: false, onFileDrop: { self.model.transcribe($0) })
            .accessibilityIdentifier("popover.transcript")
            .padding(Theme.Spacing.xxs)
            .frame(height: 150)
            .glassCard()
            .overlay {

                if self.model.transcript.isEmpty && !self.model.isBusy {

                    DropZone(title: "Drop an audio file here", hint: "Or press Record.", isCompact: true)
                }
            }
        HStack {

            Button("Transcribe File…", systemImage: "doc.badge.plus") { self.model.chooseFile() }
                .disabled(self.model.isBusy)
                .accessibilityIdentifier("popover.openFileButton")
            Spacer()
            CopyButton(identifier: "popover.copyButton")
        }
        .buttonStyle(QuietButtonStyle())
        .padding(.horizontal, -Theme.Spacing.xs)
    }
}
