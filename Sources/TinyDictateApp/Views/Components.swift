import SwiftUI
import TinyDictateCore

struct LanguagePicker: View {

    @Bindable var preferences: Preferences

    var body: some View {

        Picker("Language", selection: self.$preferences.languageMode) {

            Text("Auto").tag(LanguageMode.auto)
            Text("EN").tag(LanguageMode.english)
            Text("FA").tag(LanguageMode.persian)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Spoken language")
    }
}

struct LevelMeter: View {

    let model: AppModel
    private static let weights: [CGFloat] = [0.45, 0.7, 1, 0.8, 0.55]

    var body: some View {

        HStack(spacing: 3) {

            ForEach(Self.weights.indices, id: \.self) { index in

                Capsule().frame(width: 4, height: 4 + 18 * CGFloat(self.model.level) * Self.weights[index])
            }
        }
        .foregroundStyle(.red)
        .frame(height: 22)
        .accessibilityLabel("Input level")
    }
}

/// Recording meter, file progress and errors.
struct StatusView: View {

    let model: AppModel

    var body: some View {

        VStack(alignment: .leading, spacing: 8) {

            switch self.model.phase {

            case .idle:
                EmptyView()

            case .starting:
                self.busy("Starting…")

            case .recording:
                HStack {

                    LevelMeter(model: self.model)
                    Text("Listening…")
                }

            case .stopping:
                self.busy("Finishing…")

            case .transcribingFile:
                HStack {

                    ProgressView(value: self.model.fileProgress) {

                        Text("Transcribing \(self.model.fileName)").lineLimit(1).truncationMode(.middle)
                    }
                    Button("Cancel") { self.model.cancelFile() }
                }
            }
            if let error = self.model.error {

                HStack(alignment: .firstTextBaseline) {

                    Label(error.message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if let pane = error.settingsPane {

                        Button("Open System Settings") { SystemSettings.open(pane) }
                    }
                    Button("Dismiss") { self.model.error = nil }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func busy(_ title: String) -> some View {

        HStack {

            ProgressView().controlSize(.small)
            Text(title)
        }
    }
}

struct CopyButton: View {

    let model: AppModel

    var body: some View {

        Button(self.model.isCopied ? "Copied!" : "Copy", systemImage: self.model.isCopied ? "checkmark" : "doc.on.doc") {

            self.model.copy()
        }
        .disabled(self.model.transcript.isEmpty)
    }
}
