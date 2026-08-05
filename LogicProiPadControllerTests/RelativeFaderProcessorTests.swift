import XCTest
@testable import LogicProiPadController

final class RelativeFaderProcessorTests: XCTestCase {
    func testBeginDoesNotCreateOutput() {
        var processor = RelativeFaderProcessor()

        processor.begin(at: 100, timestamp: 1)

        XCTAssertNil(
            processor.move(
                to: 100,
                timestamp: 1.1,
                sensitivity: 0.08,
                profile: .balanced
            )?.midiDelta.nonzero
        )
    }

    func testUpwardMovementCreatesPositiveDelta() {
        var processor = RelativeFaderProcessor()
        processor.begin(at: 100, timestamp: 1)

        let output = processor.move(
            to: 80,
            timestamp: 1.1,
            sensitivity: 0.2,
            profile: .balanced
        )

        XCTAssertGreaterThan(output?.midiDelta ?? 0, 0)
    }

    func testDownwardMovementCreatesNegativeDelta() {
        var processor = RelativeFaderProcessor()
        processor.begin(at: 100, timestamp: 1)

        let output = processor.move(
            to: 120,
            timestamp: 1.1,
            sensitivity: 0.2,
            profile: .balanced
        )

        XCTAssertLessThan(output?.midiDelta ?? 0, 0)
    }

    func testFastProfileHasHigherMaximumGain() {
        let preciseGain = RelativeFaderProcessor.speedGain(
            for: 1_000,
            profile: .precise
        )
        let fastGain = RelativeFaderProcessor.speedGain(
            for: 1_000,
            profile: .fast
        )

        XCTAssertGreaterThan(fastGain, preciseGain)
    }
}

private extension Int {
    var nonzero: Int? {
        self == 0 ? nil : self
    }
}
