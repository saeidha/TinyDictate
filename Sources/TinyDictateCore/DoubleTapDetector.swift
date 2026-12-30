import Foundation

/// Recognises two quick taps of the Fn (Globe) key. Pure: timestamps are passed in.
public struct DoubleTapDetector: Sendable {

    // MARK: - Types
    public struct Configuration: Sendable, Equatable {

        /// A press held this long or longer is not a tap.
        public var maximumPress: TimeInterval
        /// Longest time from the first press to the second release.
        public var window: TimeInterval

        public init(maximumPress: TimeInterval = 0.3, window: TimeInterval = 0.4) {

            self.maximumPress = maximumPress
            self.window = window
        }
    }

    public enum Input: Sendable, Equatable {

        case function(isDown: Bool, hasOtherModifiers: Bool)
        /// Any other key, modifier or mouse button.
        case interruption
    }

    public enum RawEvent: Sendable {

        case flagsChanged, keyDown, mouseDown, mediaKey
    }

    private enum State: Sendable {

        case idle
        case firstDown(at: TimeInterval)
        case firstUp(firstDownAt: TimeInterval)
        case secondDown(firstDownAt: TimeInterval, at: TimeInterval)
    }

    // MARK: - Initializer
    public init(configuration: Configuration = Configuration()) {

        self.configuration = configuration
    }

    // MARK: - Private Properties
    private static let functionKeyCode: UInt16 = 63
    /// Sent by macOS itself after a tap of the Globe key.
    private static let globeKeyCode: UInt16 = 179
    private let configuration: Configuration
    private var state = State.idle

    // MARK: - Public Methods

    /// Translates a keyboard or mouse event; nil means it has no influence on the gesture.
    /// `isFunctionDown` alone is not enough: arrows and F-keys set that flag on their own events.
    public static func input(for event: RawEvent, keyCode: UInt16, isFunctionDown: Bool,
                             hasOtherModifiers: Bool) -> Input? {

        switch event {

        case .flagsChanged where keyCode == Self.functionKeyCode:
            .function(isDown: isFunctionDown, hasOtherModifiers: hasOtherModifiers)

        case .keyDown where keyCode == Self.globeKeyCode:
            nil

        case .flagsChanged, .keyDown, .mouseDown, .mediaKey:
            .interruption
        }
    }

    /// Returns true when the input completes a double tap.
    public mutating func handle(_ input: Input, at time: TimeInterval) -> Bool {

        guard case .function(let isDown, false) = input else {

            self.state = .idle
            return false
        }
        if isDown {

            self.press(at: time)
            return false
        }
        return self.release(at: time)
    }

    // MARK: - Private Methods
    private mutating func press(at time: TimeInterval) {

        if case .firstUp(let first) = self.state, time - first <= self.configuration.window {

            self.state = .secondDown(firstDownAt: first, at: time)
        } else {

            self.state = .firstDown(at: time)
        }
    }

    private mutating func release(at time: TimeInterval) -> Bool {

        switch self.state {

        case .firstDown(let down) where time - down < self.configuration.maximumPress:
            self.state = .firstUp(firstDownAt: down)

        case .secondDown(let first, let down) where time - down < self.configuration.maximumPress:
            if time - first <= self.configuration.window {

                self.state = .idle
                return true
            }
            self.state = .firstUp(firstDownAt: down)

        default:
            self.state = .idle
        }
        return false
    }
}
