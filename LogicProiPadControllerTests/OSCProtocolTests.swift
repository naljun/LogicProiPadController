import XCTest
@testable import LogicProiPadController

final class OSCProtocolTests: XCTestCase {
    func testFloatAndStringMessageRoundTrip() throws {
        let message = OSCMessage(
            address: "/lpic/mixer/1/volume",
            arguments: [.float(-0.25), .string("-6.0 dB")]
        )

        let data = try XCTUnwrap(OSCProtocol.encode(message))

        XCTAssertEqual(OSCProtocol.decode(data), [message])
    }

    func testIntegerMessageRoundTrip() throws {
        let message = OSCMessage(address: "/lpic/test", arguments: [.int(127)])

        let data = try XCTUnwrap(OSCProtocol.encode(message))

        XCTAssertEqual(OSCProtocol.decode(data), [message])
    }

    func testBundleDecodesAllMessages() throws {
        let first = OSCMessage(address: "/first", arguments: [.float(0.5)])
        let second = OSCMessage(address: "/second", arguments: [.string("Track 1")])
        let firstData = try XCTUnwrap(OSCProtocol.encode(first))
        let secondData = try XCTUnwrap(OSCProtocol.encode(second))
        var bundle = Data("#bundle\0".utf8)
        bundle.append(Data(repeating: 0, count: 8))
        appendSize(firstData.count, to: &bundle)
        bundle.append(firstData)
        appendSize(secondData.count, to: &bundle)
        bundle.append(secondData)

        XCTAssertEqual(OSCProtocol.decode(bundle), [first, second])
    }

    func testMalformedPacketsAreIgnored() {
        XCTAssertEqual(OSCProtocol.decode(Data([0x2F, 0x61])), [])
        XCTAssertNil(OSCProtocol.encode(OSCMessage(address: "invalid", arguments: [])))
    }

    func testRelativeFloatsStayNormalizedAndPreserveDelta() {
        let positive = OSCProtocol.relativeFloats(for: 300)
        let negative = OSCProtocol.relativeFloats(for: -300)

        XCTAssertTrue(positive.allSatisfy { (-1...1).contains($0) })
        XCTAssertTrue(negative.allSatisfy { (-1...1).contains($0) })
        XCTAssertEqual(positive.reduce(0, +) * 127, 300, accuracy: 0.001)
        XCTAssertEqual(negative.reduce(0, +) * 127, -300, accuracy: 0.001)
    }

    private func appendSize(_ size: Int, to data: inout Data) {
        var value = UInt32(size).bigEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }
}
