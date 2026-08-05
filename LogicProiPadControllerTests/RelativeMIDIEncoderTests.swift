import XCTest
@testable import LogicProiPadController

final class RelativeMIDIEncoderTests: XCTestCase {
    func testZeroCreatesNoValues() {
        XCTAssertEqual(RelativeMIDIEncoder.values(for: 0), [])
    }

    func testPositiveBoundaryValues() {
        XCTAssertEqual(RelativeMIDIEncoder.values(for: 1), [1])
        XCTAssertEqual(RelativeMIDIEncoder.values(for: 63), [63])
    }

    func testNegativeBoundaryValues() {
        XCTAssertEqual(RelativeMIDIEncoder.values(for: -1), [127])
        XCTAssertEqual(RelativeMIDIEncoder.values(for: -63), [65])
    }

    func testLargePositiveDeltaIsSplit() {
        XCTAssertEqual(RelativeMIDIEncoder.values(for: 64), [63, 1])
    }

    func testLargeNegativeDeltaIsSplit() {
        XCTAssertEqual(RelativeMIDIEncoder.values(for: -64), [65, 127])
    }

    func testEncodedValuesStayInRelativeRanges() {
        for delta in -512...512 where delta != 0 {
            let values = RelativeMIDIEncoder.values(for: delta)
            XCTAssertTrue(
                values.allSatisfy { (1...63).contains($0) || (65...127).contains($0) },
                "Unexpected value for delta \(delta): \(values)"
            )
        }
    }
}
