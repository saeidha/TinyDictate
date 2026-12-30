import SwiftUI
import TinyDictateCore

struct OnboardingView: View {

    let models: ModelStore
    @State private var includesPersian = false

    var body: some View {

        VStack(spacing: 14) {

            Image(systemName: "arrow.down.circle").font(.system(size: 44)).foregroundStyle(.tint)
            Text("Download speech models").font(.title2.bold())
            Text("TinyDictate needs a one-time download of about 37 MB. After that, dictation runs on this Mac.")
                .multilineTextAlignment(.center)
            if !self.models.isPersianInstalled {

                Toggle("Also download the dedicated Persian model (optional)", isOn: self.$includesPersian)
                    .disabled(self.models.isDownloading)
            }
            DownloadProgressList(models: self.models)
            if let message = self.models.errorMessage {

                Text(message).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            if self.models.isDownloading {

                Button("Cancel") { self.models.cancel() }
            } else {

                Button(self.models.errorMessage == nil ? "Download" : "Retry") {

                    self.models.download(includePersian: self.includesPersian)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(30)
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
