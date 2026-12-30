import AppKit
import Observation
import TinyDictateCore
import UniformTypeIdentifiers

enum Phase: Equatable {

    case idle, starting, recording, stopping, transcribingFile
}

struct AppError: Equatable {

    let message: String
    var settingsPane: SystemSettings.Pane?
}

/// The one state shared by the popover, the desktop window and the hotkey.
@MainActor
@Observable
final class AppModel {

    // MARK: - Dependency
    let preferences: Preferences
    let history: HistoryStore
    let models: ModelStore
    let hotkey: HotkeyMonitor
    @ObservationIgnored private let service: TranscriptionService
    @ObservationIgnored var onPhaseChange: (() -> Void)?
    @ObservationIgnored var onShowSurface: ((HotkeySurface) -> Void)?

    // MARK: - Initializer
    init(preferences: Preferences = Preferences(), history: HistoryStore = HistoryStore(),
         models: ModelStore = ModelStore(), hotkey: HotkeyMonitor = HotkeyMonitor()) {

        self.preferences = preferences
        self.history = history
        self.models = models
        self.hotkey = hotkey
        let engine = TinyASREngine(modelDirectory: models.directory,
                                   idleTimeout: preferences.isIdleUnloadEnabled ? Self.idleTimeout : nil)
        self.service = TranscriptionService(engine: engine)
        hotkey.onTrigger = { [weak self] in self?.hotkeyPressed() }
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 AppModel")
        #endif
    }

    // MARK: - Private Properties
    private static let idleTimeout = Duration.seconds(300)
    private static let meterInterval = Duration.milliseconds(66)
    @ObservationIgnored private var isStopRequested = false
    @ObservationIgnored private var fileTask: Task<Void, Never>?
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var meterDate = ContinuousClock.now
    /// Tells apart the current job from late results of an earlier one.
    @ObservationIgnored private var job = 0

    // MARK: - Public Properties
    private(set) var phase = Phase.idle {

        didSet { self.onPhaseChange?() }
    }

    var transcript = ""
    private(set) var detectedLanguage: SpeechLanguage?
    private(set) var level: Float = 0
    private(set) var fileProgress = 0.0
    private(set) var fileName = ""
    private(set) var isCopied = false
    var error: AppError?
    var isBusy: Bool { self.phase != .idle }
    var isLive: Bool { self.phase == .starting || self.phase == .recording }
    var canToggleRecording: Bool { self.phase == .idle || self.isLive }

    // MARK: - Public Methods
    func toggleRecording() {

        if self.isLive {

            self.stopRecording()
        } else {

            self.startRecording()
        }
    }

    func startRecording() {

        guard self.phase == .idle else { return }
        guard self.models.isReady else {

            self.onShowSurface?(.window)
            return
        }
        self.begin(.starting)
        self.isStopRequested = false
        let job = self.job
        let mode = self.preferences.languageMode
        Task { await self.record(mode, job: job) }
    }

    func stopRecording() {

        if self.phase == .starting {

            self.isStopRequested = true
            return
        }
        guard self.phase == .recording else { return }
        self.phase = .stopping
        Task {

            do {

                let result = try await self.service.stopLive()
                self.transcript = result.text
                self.show(result.language)
                self.complete()
            } catch {

                self.report(error)
                self.complete()
            }
        }
    }

    func chooseFile() {

        guard self.phase == .idle else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.allowsOtherFileTypes = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in

            guard response == .OK, let url = panel.url else { return }
            self.transcribe(url)
        }
    }

    func transcribe(_ url: URL) {

        guard self.models.isReady else {

            self.onShowSurface?(.window)
            return
        }
        guard self.phase == .idle else {

            self.error = AppError(message: "Finish the current transcription before opening another file.")
            return
        }
        self.begin(.transcribingFile)
        self.fileName = url.lastPathComponent
        self.fileProgress = 0
        let job = self.job
        let mode = self.preferences.languageMode
        self.fileTask = Task {

            do {

                for try await update in self.service.transcribe(file: url, mode: mode) {

                    guard job == self.job else { return }
                    self.transcript = update.text
                    self.fileProgress = update.progress
                    self.show(update.language)
                }
                guard job == self.job else { return }
                self.complete()
            } catch {

                guard job == self.job, !Task.isCancelled else { return }
                self.report(error)
                self.phase = .idle
            }
        }
    }

    func cancelFile() {

        guard self.phase == .transcribingFile else { return }
        self.job += 1
        self.fileTask?.cancel()
        self.phase = .idle
    }

    func clear() {

        guard self.phase == .idle else { return }
        self.transcript = ""
        self.detectedLanguage = nil
        self.error = nil
    }

    func copy(_ text: String? = nil) {

        let text = text ?? self.transcript
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        self.isCopied = true
        self.copiedTask?.cancel()
        self.copiedTask = Task {

            guard (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            self.isCopied = false
        }
    }

    func save() {

        guard !self.transcript.isEmpty else { return }
        let text = self.transcript
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "Transcript.txt"
        panel.begin { response in

            guard response == .OK, let url = panel.url else { return }
            do {

                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {

                self.report(error)
            }
        }
    }

    func applyIdleUnload() {

        let timeout = self.preferences.isIdleUnloadEnabled ? Self.idleTimeout : nil
        Task { await self.service.engine.setIdleTimeout(timeout) }
    }

    /// Removes the model files, and fetches them again when `shouldDownload` is true.
    func resetModels(shouldDownload: Bool) {

        guard self.phase == .idle, !self.models.isDownloading else { return }
        let includePersian = self.models.isPersianInstalled
        Task {

            await self.service.engine.unload()
            await self.models.deleteAll()
            if shouldDownload { self.models.download(includePersian: includePersian) }
        }
    }

    func refreshHotkey() {

        self.hotkey.refresh(isEnabled: self.preferences.isHotkeyEnabled)
    }

    // MARK: - Private Methods
    private func hotkeyPressed() {

        guard self.models.isReady else {

            self.onShowSurface?(.window)
            return
        }
        switch self.phase {

        case .idle:
            self.onShowSurface?(self.preferences.hotkeySurface)
            self.startRecording()

        case .starting, .recording:
            self.stopRecording()

        case .stopping, .transcribingFile:
            break
        }
    }

    private func begin(_ phase: Phase) {

        self.job += 1
        self.transcript = ""
        self.detectedLanguage = nil
        self.error = nil
        self.level = 0
        self.phase = phase
    }

    private func record(_ mode: LanguageMode, job: Int) async {

        if AudioCaptureManager.permission == .undetermined {

            _ = await AudioCaptureManager.requestPermission()
        }
        guard AudioCaptureManager.permission == .granted else {

            self.report(AudioCaptureError.permissionDenied)
            self.phase = .idle
            return
        }
        guard !self.isStopRequested else {

            self.phase = .idle
            return
        }
        do {

            let updates = try await self.service.startLive(mode)
            self.phase = .recording
            if self.isStopRequested { self.stopRecording() }
            for try await update in updates {

                guard job == self.job, self.phase != .idle else { return }
                self.apply(update)
            }
        } catch {

            guard job == self.job, self.phase != .idle else { return }
            self.report(error)
            // A failure while recording still leaves the text recognized so far.
            if self.phase == .recording {

                self.stopRecording()
            } else if self.phase == .starting {

                self.phase = .idle
            }
        }
    }

    private func apply(_ update: LiveUpdate) {

        switch update {

        case .level(let level):
            let now = ContinuousClock.now
            guard now - self.meterDate >= Self.meterInterval else { return }
            self.meterDate = now
            self.level = level

        case .transcript(let snapshot):
            self.transcript = snapshot.text
            self.show(snapshot.language)
        }
    }

    private func show(_ language: SpeechLanguage?) {

        self.detectedLanguage = self.preferences.languageMode == .auto ? language : nil
    }

    private func complete() {

        self.level = 0
        self.phase = .idle
        guard !self.transcript.isEmpty else { return }
        self.history.add(self.transcript)
        if self.preferences.isAutoCopyEnabled { self.copy() }
    }

    private func report(_ error: any Error) {

        let pane: SystemSettings.Pane? = error as? AudioCaptureError == .permissionDenied ? .microphone : nil
        self.error = AppError(message: error.localizedDescription, settingsPane: pane)
    }
}
