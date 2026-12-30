import SwiftUI
import TinyDictateCore

/// Compact language selector.
struct LanguagePill: View {

    let preferences: Preferences
    let identifierPrefix: String
    /// Off in the toolbar, where the system already draws a capsule around the item.
    var isOutlined = true

    var body: some View {

        HStack(spacing: 2) {

            self.segment("Auto", name: "Auto", mode: .auto, identifier: "auto")
            self.segment("EN", name: "English", mode: .english, identifier: "english")
            self.segment("FA", name: "Persian", mode: .persian, identifier: "persian")
        }
        .padding(2)
        .overlay { Capsule().strokeBorder(self.isOutlined ? Theme.Palette.stroke : .clear, lineWidth: 1) }
        .fixedSize()
        .help("Spoken language")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Language")
    }

    private func segment(_ title: String, name: String, mode: LanguageMode, identifier: String) -> some View {

        let isSelected = self.preferences.languageMode == mode
        return Button {

            self.preferences.languageMode = mode
        } label: {

            Text(title)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Theme.Palette.accent : .secondary)
                .padding(.horizontal, Theme.Spacing.s - 2)
                .padding(.vertical, 3)
                .background(isSelected ? Theme.Palette.accent.opacity(0.16) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("\(self.identifierPrefix).language.\(identifier)Button")
    }
}

struct LevelMeter: View {

    @Environment(AppModel.self) private var model
    private static let weights: [CGFloat] = [0.45, 0.7, 1, 0.8, 0.55]

    var body: some View {

        HStack(spacing: 3) {

            ForEach(Self.weights.indices, id: \.self) { index in

                Capsule().frame(width: 3, height: 3 + 15 * CGFloat(self.model.level) * Self.weights[index])
            }
        }
        .foregroundStyle(Theme.Palette.accent)
        .frame(height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Input level")
        .accessibilityIdentifier("status.levelMeter")
    }
}

/// Recording meter, file progress and errors. Takes no space when there is nothing to say.
struct StatusView: View {

    @Environment(AppModel.self) private var model

    var body: some View {

        if self.model.isBusy || self.model.error != nil {

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {

                self.activity
                if let error = self.model.error { self.errorRow(error) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.s)
            .glassCard()
        }
    }

    @ViewBuilder private var activity: some View {

        switch self.model.phase {

        case .idle:
            EmptyView()

        case .starting:
            self.busy("Starting…")

        case .recording:
            HStack(spacing: Theme.Spacing.s) {

                LevelMeter()
                Text("Listening…").foregroundStyle(.secondary)
            }

        case .stopping:
            self.busy("Finishing…")

        case .transcribingFile:
            HStack(spacing: Theme.Spacing.s) {

                ProgressView(value: self.model.fileProgress) {

                    Text("Transcribing \(self.model.fileName)").lineLimit(1).truncationMode(.middle)
                }
                Button("Cancel") { self.model.cancelFile() }
                    .accessibilityIdentifier("status.cancelButton")
            }
        }
    }

    private func errorRow(_ error: AppError) -> some View {

        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {

            Label(error.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.Palette.danger)
                .fixedSize(horizontal: false, vertical: true)
            HStack {

                if let pane = error.settingsPane {

                    Button("Open System Settings") { SystemSettings.open(pane) }
                        .accessibilityIdentifier("status.systemSettingsButton")
                }
                Button("Dismiss") { self.model.error = nil }
                    .accessibilityIdentifier("status.dismissButton")
            }
        }
    }

    private func busy(_ title: String) -> some View {

        HStack(spacing: Theme.Spacing.xs) {

            ProgressView().controlSize(.small)
            Text(title).foregroundStyle(.secondary)
        }
    }
}

struct CopyButton: View {

    let identifier: String
    @Environment(AppModel.self) private var model

    var body: some View {

        Button(self.model.isCopied ? "Copied!" : "Copy", systemImage: self.model.isCopied ? "checkmark" : "doc.on.doc") {

            self.model.copy()
        }
        .disabled(self.model.transcript.isEmpty)
        .accessibilityIdentifier(self.identifier)
    }
}

/// Shown over an empty transcript.
struct DropZone: View {

    let title: String
    let hint: String
    var isCompact = false

    var body: some View {

        VStack(spacing: self.isCompact ? Theme.Spacing.xxs : Theme.Spacing.xs) {

            Image(systemName: "waveform")
                .font(self.isCompact ? .title3 : .largeTitle)
                .foregroundStyle(Theme.Palette.accent)
            Text(self.title).font(self.isCompact ? .callout : .title3.weight(.medium))
            Text(self.hint).font(.callout).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(self.isCompact ? Theme.Spacing.s : Theme.Spacing.xl)
        .frame(maxWidth: self.isCompact ? .infinity : 360, maxHeight: self.isCompact ? .infinity : nil)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: Theme.Radius.zone))
        .overlay {

            RoundedRectangle(cornerRadius: Theme.Radius.zone)
                .strokeBorder(Theme.Palette.stroke, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("transcript.dropZone")
    }
}
