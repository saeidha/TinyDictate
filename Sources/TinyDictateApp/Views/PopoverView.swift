import SwiftUI

struct PopoverView: View {

    @Bindable var model: AppModel
    let openWindow: () -> Void

    var body: some View {

        VStack(alignment: .leading, spacing: 10) {

            LanguagePicker(preferences: self.model.preferences)
                .frame(maxWidth: .infinity)
                .disabled(self.model.isBusy)
            if self.model.models.isReady {

                self.controls
            } else {

                Text("Speech models need to be downloaded first.")
                Button("Set Up…", action: self.openWindow)
            }
            Divider()
            HStack {

                Button("Open Desktop Window", action: self.openWindow)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(12)
        .frame(width: 340)
        .dropDestination(for: URL.self) { urls, _ in

            guard let url = urls.first(where: \.isFileURL) else { return false }
            self.model.transcribe(url)
            return true
        }
    }

    @ViewBuilder private var controls: some View {

        Button {

            self.model.toggleRecording()
        } label: {

            Label(self.model.isLive ? "Stop (⌘R)" : "Start Live Dictation (⌘R)",
                  systemImage: self.model.isLive ? "stop.fill" : "mic.fill")
                .frame(maxWidth: .infinity)
        }
        .keyboardShortcut("r")
        .controlSize(.large)
        .disabled(!self.model.canToggleRecording)
        Button("Transcribe Audio File…", systemImage: "doc.badge.plus") { self.model.chooseFile() }
            .disabled(self.model.isBusy)
        StatusView(model: self.model)
        TranscriptEditor(text: self.$model.transcript, isEditable: false,
                         onFileDrop: { self.model.transcribe($0) })
            .frame(height: 150)
            .background(.background, in: .rect(cornerRadius: 6))
        CopyButton(model: self.model)
    }
}
