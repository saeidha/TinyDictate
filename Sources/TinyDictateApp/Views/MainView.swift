import SwiftUI
import TinyDictateCore

struct MainView: View {

    @Bindable var model: AppModel
    let openSettings: () -> Void
    let setPinned: (Bool) -> Void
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
        .frame(minWidth: 620, minHeight: 360)
        .toolbar { self.toolbar }
    }

    private var content: some View {

        HStack(spacing: 0) {

            if self.isHistoryShown {

                HistoryView(model: self.model).frame(width: 220)
                Divider()
            }
            VStack(spacing: 0) {

                StatusView(model: self.model).padding(.horizontal, 12).padding(.vertical, 6)
                self.editor
                Divider()
                self.actionBar.padding(10)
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

                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    private var editor: some View {

        TranscriptEditor(text: self.$model.transcript, isEditable: !self.model.isBusy,
                         onFileDrop: { self.model.transcribe($0) })
            .overlay {

                if self.model.transcript.isEmpty && !self.model.isBusy {

                    ContentUnavailableView("Drop an audio file here", systemImage: "waveform",
                                           description: Text("Or press Record, or type."))
                        .allowsHitTesting(false)
                }
            }
    }

    private var actionBar: some View {

        HStack {

            CopyButton(model: self.model)
            Button("Clear", systemImage: "trash") { self.model.clear() }
                .disabled(self.model.isBusy || self.model.transcript.isEmpty)
            Button("Save as .txt…", systemImage: "square.and.arrow.down") { self.model.save() }
                .disabled(self.model.transcript.isEmpty)
            Spacer()
            if let language = self.model.detectedLanguage {

                Text(language == .persian ? "Detected: Persian" : "Detected: English")
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .capsule)
            }
            Text("\(self.model.transcript.split(whereSeparator: \.isWhitespace).count) words · "
                 + "\(self.model.transcript.count) characters")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .lineLimit(1)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {

        ToolbarItem(placement: .navigation) {

            Toggle("History", systemImage: "sidebar.left", isOn: self.$isHistoryShown)
                .help("Show history")
        }
        ToolbarItemGroup(placement: .primaryAction) {

            LanguagePicker(preferences: self.model.preferences).disabled(self.model.isBusy)
            Button(self.model.isLive ? "Stop" : "Record",
                   systemImage: self.model.isLive ? "stop.circle.fill" : "record.circle") {

                self.model.toggleRecording()
            }
            .disabled(!self.model.canToggleRecording || !self.model.models.isReady)
            .help("Start or stop dictation (⌘R)")
            Button("Open File", systemImage: "doc.badge.plus") { self.model.chooseFile() }
                .disabled(self.model.isBusy || !self.model.models.isReady)
                .help("Transcribe an audio file (⌘O)")
            Toggle("Pin", systemImage: self.isPinned ? "pin.fill" : "pin", isOn: self.$isPinned)
                .help("Float on top")
                .onChange(of: self.isPinned) { self.setPinned(self.isPinned) }
            Button("Settings", systemImage: "gearshape", action: self.openSettings)
                .help("Settings (⌘,)")
        }
    }
}

private struct HistoryView: View {

    let model: AppModel

    var body: some View {

        VStack(spacing: 0) {

            List(self.model.history.entries) { entry in

                let isRightToLeft = TextDirection.isRightToLeft(entry.text)
                VStack(alignment: .leading, spacing: 4) {

                    Text(entry.text)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
                    HStack {

                        Text(entry.date, format: .dateTime.month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Copy", systemImage: "doc.on.doc") { self.model.copy(entry.text) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                    }
                }
            }
            Button("Clear History") { self.model.history.clear() }
                .disabled(self.model.history.entries.isEmpty)
                .padding(8)
        }
    }
}
