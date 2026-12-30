import AppKit
import Observation
import TinyDictateCore

/// Watches for a double tap of Fn with a passive (listen only) event tap.
@MainActor
@Observable
final class HotkeyMonitor {

    // MARK: - Dependency
    @ObservationIgnored var onTrigger: (() -> Void)?

    // MARK: - Initializer
    init(configuration: DoubleTapDetector.Configuration = .init()) {

        self.configuration = configuration
        self.detector = DoubleTapDetector(configuration: configuration)
    }

    // MARK: - Life Cycle
    deinit {

        #if DEBUG
        print("🗑 HotkeyMonitor")
        #endif
    }

    // MARK: - Private Properties
    private let configuration: DoubleTapDetector.Configuration
    private var detector: DoubleTapDetector
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    // MARK: - Public Properties
    private(set) var isGranted = false
    private(set) var isListening = false

    // MARK: - Public Methods

    /// Re-checks the permission and installs or removes the tap.
    func refresh(isEnabled: Bool) {

        self.isGranted = CGPreflightListenEventAccess() || AXIsProcessTrusted()
        if isEnabled && self.isGranted {

            self.start()
        } else {

            self.stop()
        }
    }

    /// Adds the app to the Input Monitoring list and opens that pane.
    func requestPermission() {

        _ = CGRequestListenEventAccess()
        SystemSettings.open(.inputMonitoring)
    }

    // MARK: - Private Methods
    private func start() {

        guard self.tap == nil else { return }
        let types: [UInt32] = [
            CGEventType.flagsChanged.rawValue, CGEventType.keyDown.rawValue, CGEventType.leftMouseDown.rawValue,
            CGEventType.rightMouseDown.rawValue, CGEventType.otherMouseDown.rawValue,
            UInt32(NSEvent.EventType.systemDefined.rawValue),
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: Self.callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        self.isListening = true
    }

    private func stop() {

        if let tap = self.tap { CFMachPortInvalidate(tap) }
        if let source = self.source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        self.tap = nil
        self.source = nil
        self.isListening = false
        self.detector = DoubleTapDetector(configuration: self.configuration)
    }

    private func reenable() {

        self.detector = DoubleTapDetector(configuration: self.configuration)
        if let tap = self.tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    private func handle(_ input: DoubleTapDetector.Input, at time: TimeInterval) {

        guard self.detector.handle(input, at: time) else { return }
        // Leave the tap callback before doing any UI work.
        Task { self.onTrigger?() }
    }

    /// Runs on the main run loop, where the source was added.
    private static let callback: CGEventTapCallBack = { _, type, event, info in

        let passed = Unmanaged.passUnretained(event)
        guard let info else { return passed }
        let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(info).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {

            MainActor.assumeIsolated { monitor.reenable() }
            return passed
        }
        guard let event = NSEvent(cgEvent: event), let input = HotkeyMonitor.input(for: event) else { return passed }
        let time = event.timestamp
        MainActor.assumeIsolated { monitor.handle(input, at: time) }
        return passed
    }

    private nonisolated static func input(for event: NSEvent) -> DoubleTapDetector.Input? {

        let kind: DoubleTapDetector.RawEvent
        var keyCode: UInt16 = 0
        switch event.type {

        case .flagsChanged:
            kind = .flagsChanged
            keyCode = event.keyCode

        case .keyDown:
            kind = .keyDown
            keyCode = event.keyCode

        case .systemDefined:
            // Subtype 8 is a media key (volume, brightness, ...).
            guard event.subtype.rawValue == 8 else { return nil }
            kind = .mediaKey

        default:
            kind = .mouseDown
        }
        let flags = event.modifierFlags
        return DoubleTapDetector.input(for: kind, keyCode: keyCode, isFunctionDown: flags.contains(.function),
                                       hasOtherModifiers: !flags.isDisjoint(with: [.shift, .control, .option, .command]))
    }
}
