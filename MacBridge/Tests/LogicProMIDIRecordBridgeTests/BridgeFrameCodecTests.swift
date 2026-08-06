import BridgeProtocol
import XCTest

final class BridgeFrameCodecTests: XCTestCase {
    func testSharedHandshakeUsesRecognizedFramePrefix() throws {
        let encoded = try XCTUnwrap(
            BridgeFrameCodec.encode(
                lane: .control,
                payload: BridgeProtocolConstants.handshakePayload
            )
        )

        XCTAssertTrue(BridgeFrameCodec.hasFramePrefix(encoded))
        XCTAssertFalse(BridgeFrameCodec.hasFramePrefix([0xF0, 0x7D]))
        XCTAssertEqual(
            BridgeFrameCodec.decode(encoded),
            BridgeFrame(lane: .control, payload: BridgeProtocolConstants.handshakePayload)
        )

        let acknowledgement = try XCTUnwrap(
            BridgeFrameCodec.encode(
                lane: .control,
                payload: BridgeProtocolConstants.handshakeAcknowledgementPayload
            )
        )
        XCTAssertEqual(
            BridgeFrameCodec.decode(acknowledgement),
            BridgeFrame(
                lane: .control,
                payload: BridgeProtocolConstants.handshakeAcknowledgementPayload
            )
        )
    }

    func testMCUSysExRoundTripPreservesHighBits() throws {
        let payload: [UInt8] = [0xF0, 0x00, 0x00, 0x66, 0x14, 0x12, 0x80, 0xFF, 0xF7]
        let encoded = try XCTUnwrap(BridgeFrameCodec.encode(lane: .mcu, payload: payload))
        XCTAssertTrue(encoded.dropFirst().dropLast().allSatisfy { $0 < 0x80 })
        XCTAssertEqual(BridgeFrameCodec.decode(encoded), BridgeFrame(lane: .mcu, payload: payload))
    }

    func testStreamDecoderHandlesSplitAndConsecutiveFrames() throws {
        let first = try XCTUnwrap(BridgeFrameCodec.encode(lane: .mcu, payload: [0xE0, 0x00, 0x40]))
        let second = try XCTUnwrap(BridgeFrameCodec.encode(lane: .instrument, payload: [0xB0, 0x01, 0x7F]))
        var decoder = BridgeFrameStreamDecoder()
        XCTAssertTrue(decoder.consume(Array(first.prefix(4))).isEmpty)
        XCTAssertEqual(
            decoder.consume(Array(first.dropFirst(4)) + second),
            [
                BridgeFrame(lane: .mcu, payload: [0xE0, 0x00, 0x40]),
                BridgeFrame(lane: .instrument, payload: [0xB0, 0x01, 0x7F])
            ]
        )
    }

    func testChecksumFailureIsIgnored() throws {
        var encoded = try XCTUnwrap(BridgeFrameCodec.encode(lane: .instrument, payload: [0xB0, 0x0B, 0x40]))
        encoded[encoded.count - 2] ^= 1
        XCTAssertNil(BridgeFrameCodec.decode(encoded))
    }
}
