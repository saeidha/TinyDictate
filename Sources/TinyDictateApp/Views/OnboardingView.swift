import SwiftUI
import TinyDictateCore

struct OnboardingView: View {

    let models: ModelStore
    @State private var includesPersian = false

    var body: some View {

        VStack(spacing: Theme.Spacing.m) {

            Image(systemName: "arrow.down.circle")
                .font(.largeTitle)
                .foregroundStyle(Theme.Palette.accent)
                .accessibilityHidden(true)
            Text("Download speech models").font(.title2.weight(.semibold))
            Text("TinyDictate needs a one-time download of about 37 MB. After that, dictation runs on this Mac.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !self.models.isPersianInstalled {

                Toggle("Also download the dedicated Persian model (optional)", isOn: self.$includesPersian)
                    .disabled(self.models.isDownloading)
                    .accessibilityIdentifier("onboarding.persianToggle")
            }
            DownloadProgressList(models: self.models)
            if let message = self.models.errorMessage {

                Text(message).foregroundStyle(Theme.Palette.danger).multilineTextAlignment(.center)
            }
            if self.models.isDownloading {

                Button("Cancel") { self.models.cancel() }
                    .accessibilityIdentifier("onboarding.cancelButton")
            } else {

                Button(self.models.errorMessage == nil ? "Download" : "Retry") {

                    self.models.download(includePersian: self.includesPersian)
                }
                .buttonStyle(AccentButtonStyle())
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("onboarding.downloadButton")
            }
        }
        .padding(Theme.Spacing.xl)
        .glassCard(radius: Theme.Radius.zone)
        .padding(Theme.Spacing.l)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DownloadProgressList: View {

    let models: ModelStore

    var body: some View {

        if self.models.isDownloading {

            VStack {

                ForEach(self.models.files, id: \.self) { file in

                    ProgressView(value: self.models.progress[file] ?? 0) { Text(file).font(.caption) }
                }
            }
        }
    }
}
