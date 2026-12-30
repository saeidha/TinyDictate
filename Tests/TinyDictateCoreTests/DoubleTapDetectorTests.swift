import TinyDictateCore
import XCTest

final class DoubleTapDetectorTests: XCTestCase {

    private let down = DoubleTapDetector.Input.function(isDown: true, hasOtherModifiers: false)
    private let up = DoubleTapDetector.Input.function(isDown: false, hasOtherModifiers: false)

    /// Number of triggers for a sequence of timed inputs.
    private func triggers(_ events: [(DoubleTapDetector.Input, TimeInterval)],
                          configuration: DoubleTapDetector.Configuration = .init()) -> Int {

        var detector = DoubleTapDetector(configuration: configuration)
        return events.filter { detector.handle($0.0, at: $0.1) }.count
    }

    func testDoubleTapTriggersOnSecondRelease() {

        var detector = DoubleTapDetector()
        XCTAssertFalse(detector.handle(self.down, at: 10))
        XCTAssertFalse(detector.handle(self.up, at: 10.08))
        XCTAssertFalse(detector.handle(self.down, at: 10.2))
        XCTAssertTrue(detector.handle(self.up, at: 10.28))
    }

    func testSingleTapDoesNotTrigger() {

        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.1)]), 0)
    }

    func testHoldingNeverTriggers() {

        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 2)]), 0)
        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.3), (self.down, 0.32), (self.up, 0.38)]), 0)
        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.05), (self.down, 0.06), (self.up, 0.38)]), 0)
    }

    func testSecondReleaseOutsideWindowDoesNotTrigger() {

        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.1), (self.down, 0.35), (self.up, 0.45)]), 0)
        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.1), (self.down, 1), (self.up, 1.1)]), 0)
    }

    func testLateSecondTapStartsANewPair() {

        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.1), (self.down, 0.35), (self.up, 0.45),
                                      (self.down, 0.55), (self.up, 0.65)]), 1)
    }

    func testFourTapsTriggerTwiceAndThreeOnce() {

        let taps = (0..<4).flatMap { [(self.down, Double($0) * 0.15), (self.up, Double($0) * 0.15 + 0.05)] }
        XCTAssertEqual(self.triggers(taps), 2)
        XCTAssertEqual(self.triggers(Array(taps.prefix(6))), 1)
    }

    func testInterruptionAnywhereCancels() {

        let taps = [(self.down, 0.0), (self.up, 0.08), (self.down, 0.16), (self.up, 0.24)]
        for index in 1..<taps.count {

            var events = taps
            events.insert((.interruption, taps[index].1 - 0.01), at: index)
            XCTAssertEqual(self.triggers(events), 0, "interruption before event \(index)")
        }
    }

    func testOtherModifiersCancel() {

        let shiftedDown = DoubleTapDetector.Input.function(isDown: true, hasOtherModifiers: true)
        let shiftedUp = DoubleTapDetector.Input.function(isDown: false, hasOtherModifiers: true)
        XCTAssertEqual(self.triggers([(shiftedDown, 0), (shiftedUp, 0.05), (shiftedDown, 0.1), (shiftedUp, 0.15)]), 0)
        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.05), (self.down, 0.1), (shiftedUp, 0.15)]), 0)
    }

    func testStrayReleaseIsIgnored() {

        XCTAssertEqual(self.triggers([(self.up, 0), (self.down, 0.1), (self.up, 0.15)]), 0)
    }

    func testConfigurableTiming() {

        let slow = DoubleTapDetector.Configuration(maximumPress: 0.5, window: 1)
        XCTAssertEqual(self.triggers([(self.down, 0), (self.up, 0.4), (self.down, 0.5), (self.up, 0.9)],
                                     configuration: slow), 1)
    }

    func testEventTranslation() {

        func input(_ event: DoubleTapDetector.RawEvent, _ keyCode: UInt16, fn: Bool = true) -> DoubleTapDetector.Input? {

            DoubleTapDetector.input(for: event, keyCode: keyCode, isFunctionDown: fn, hasOtherModifiers: false)
        }
        XCTAssertEqual(input(.flagsChanged, 63), self.down)
        XCTAssertEqual(input(.flagsChanged, 63, fn: false), self.up)
        XCTAssertEqual(input(.flagsChanged, 56), .interruption)
        XCTAssertEqual(input(.keyDown, 123), .interruption) // Left arrow carries the Fn flag.
        XCTAssertEqual(input(.keyDown, 122), .interruption) // F1
        XCTAssertEqual(input(.keyDown, 117), .interruption) // Forward delete
        XCTAssertEqual(input(.mouseDown, 0), .interruption)
        XCTAssertEqual(input(.mediaKey, 0), .interruption)
        XCTAssertNil(input(.keyDown, 179))
    }
}
