import CoreMIDI
import XCTest
@testable import LogicProiPadController

final class MCUProtocolTests: XCTestCase {
    func testMultipleMIDIPacketsAreDecodedFromOriginalPacketListMemory() {
        var packetList = MIDIPacketList()
        var packet = MIDIPacketListInit(&packetList)
        let first: [UInt8] = [0xE0, 0x00, 0x40]
        let second: [UInt8] = [0xE1, 0x7F, 0x7F]

        first.withUnsafeBufferPointer { buffer in
            packet = MIDIPacketListAdd(
                &packetList,
                MemoryLayout<MIDIPacketList>.size,
                packet,
                0,
                buffer.count,
                buffer.baseAddress!
            )
        }
        second.withUnsafeBufferPointer { buffer in
            packet = MIDIPacketListAdd(
                &packetList,
                MemoryLayout<MIDIPacketList>.size,
                packet,
                1,
                buffer.count,
                buffer.baseAddress!
            )
        }

        let bytes = withUnsafePointer(to: &packetList) {
            MIDIPacketListDecoder.bytes(from: $0)
        }

        XCTAssertEqual(bytes, first + second)
    }

    func testFaderBoundaryEncoding() {
        XCTAssertEqual(MCUProtocol.fader(slot: 0, value: 0), [0xE0, 0x00, 0x00])
        XCTAssertEqual(MCUProtocol.fader(slot: 7, value: 8_192), [0xE7, 0x00, 0x40])
        XCTAssertEqual(MCUProtocol.fader(slot: 7, value: 16_383), [0xE7, 0x7F, 0x7F])
        XCTAssertNil(MCUProtocol.fader(slot: 8, value: 0))
        XCTAssertNil(MCUProtocol.fader(slot: 0, value: 16_384))
    }

    func testTouchAndBankEncoding() {
        XCTAssertEqual(MCUProtocol.touch(slot: 0, isTouched: true), [0x90, 0x68, 0x7F])
        XCTAssertEqual(MCUProtocol.touch(slot: 7, isTouched: false), [0x90, 0x6F, 0x00])
        XCTAssertEqual(MCUProtocol.bank(direction: .left, isPressed: true), [0x90, 0x2E, 0x7F])
        XCTAssertEqual(MCUProtocol.bank(direction: .right, isPressed: false), [0x90, 0x2F, 0x00])
    }

    func testChannelSelectEncoding() {
        XCTAssertEqual(MCUProtocol.select(slot: 0, isPressed: true), [0x90, 0x18, 0x7F])
        XCTAssertEqual(MCUProtocol.select(slot: 7, isPressed: false), [0x90, 0x1F, 0x00])
        XCTAssertNil(MCUProtocol.select(slot: 8, isPressed: true))
    }

    func testRelativePanEncoding() {
        XCTAssertEqual(MCUProtocol.pan(slot: 0, delta: 1), [[0xB0, 0x10, 0x01]])
        XCTAssertEqual(MCUProtocol.pan(slot: 7, delta: -1), [[0xB0, 0x17, 0x41]])
        XCTAssertEqual(MCUProtocol.pan(slot: 2, delta: 64), [
            [0xB0, 0x12, 0x3F],
            [0xB0, 0x12, 0x01]
        ])
        XCTAssertTrue(MCUProtocol.pan(slot: 8, delta: 1).isEmpty)
        XCTAssertTrue(MCUProtocol.pan(slot: 0, delta: 0).isEmpty)
    }

    func testRelativeFaderAdjustmentIsClamped() {
        XCTAssertEqual(MCUProtocol.adjustedFaderValue(currentValue: 100, delta: 25), 125)
        XCTAssertEqual(MCUProtocol.adjustedFaderValue(currentValue: 10, delta: -100), 0)
        XCTAssertEqual(MCUProtocol.adjustedFaderValue(currentValue: 16_380, delta: 100), 16_383)
    }

    func testPitchBendParsingWithRunningStatus() {
        var parser = MCUMessageParser()

        let messages = parser.consume([0xE0, 0x00, 0x00, 0x7F, 0x7F])

        XCTAssertEqual(messages, [
            .fader(slot: 0, value: 0),
            .fader(slot: 0, value: 16_383)
        ])
    }

    func testPanRingFeedbackParsing() {
        var parser = MCUMessageParser()

        let messages = parser.consume([0xB0, 0x30, 0x16, 0x37, 0x2B])

        XCTAssertEqual(messages, [
            .pan(slot: 0, position: 6),
            .pan(slot: 7, position: 11)
        ])
    }

    func testSplitLCDSystemExclusiveParsing() {
        var parser = MCUMessageParser()

        XCTAssertTrue(parser.consume([0xF0, 0x00, 0x00, 0x66]).isEmpty)
        let messages = parser.consume([0x14, 0x12, 0x00, 0x54, 0x52, 0x31, 0xF7])

        XCTAssertEqual(messages, [.lcd(offset: 0, bytes: [0x54, 0x52, 0x31])])
    }

    func testUnsupportedSystemExclusiveIsIgnored() {
        var parser = MCUMessageParser()

        let messages = parser.consume([0xF0, 0x00, 0x00, 0x66, 0x15, 0x12, 0x00, 0x41, 0xF7])

        XCTAssertTrue(messages.isEmpty)
    }
}

final class MCUControllerStateTests: XCTestCase {
    func testFaderAndLCDFeedbackUpdateChannel() {
        var state = MCUControllerState()

        state.apply(.fader(slot: 0, value: 12_345))
        state.apply(.pan(slot: 0, position: 6))
        state.apply(.lcd(offset: 0, bytes: Array("Track 1".utf8)))
        state.apply(.lcd(offset: 56, bytes: Array("-6.0dB ".utf8)))

        XCTAssertEqual(state.channels[0].faderValue, 12_345)
        XCTAssertEqual(state.channels[0].panPosition, 6)
        XCTAssertEqual(state.channels[0].trackName, "Track 1")
        XCTAssertEqual(state.channels[0].displayText, "-6.0dB")
    }

    func testBankChangeClearsStaleFeedback() {
        var state = MCUControllerState()
        state.apply(.fader(slot: 0, value: 8_192))
        state.apply(.pan(slot: 0, position: 4))
        state.apply(.lcd(offset: 0, bytes: Array("Track 1".utf8)))

        state.resetForBankChange()

        XCTAssertFalse(state.channels[0].hasFeedback)
        XCTAssertFalse(state.channels[0].hasPanFeedback)
        XCTAssertEqual(state.channels[0].trackName, "")
        XCTAssertEqual(state.channels[0].displayText, "")
    }
}

final class MCUControlSelectionTests: XCTestCase {
    func testOrdinaryPressSelectsOnlyTarget() {
        var selection = MCUControlSelection()

        XCTAssertTrue(selection.beginPress(.pan(slot: 2)))
        selection.endPress(.pan(slot: 2))

        XCTAssertEqual(selection.selectedTargets, [.pan(slot: 2)])
    }

    func testHeldSameKindPressTogglesGroupMembership() {
        var selection = MCUControlSelection()

        XCTAssertTrue(selection.beginPress(.volume(slot: 0)))
        XCTAssertTrue(selection.beginPress(.volume(slot: 2)))
        selection.endPress(.volume(slot: 2))
        XCTAssertEqual(selection.selectedTargets, [.volume(slot: 0), .volume(slot: 2)])

        XCTAssertTrue(selection.beginPress(.volume(slot: 2)))
        selection.endPress(.volume(slot: 2))
        selection.endPress(.volume(slot: 0))
        XCTAssertEqual(selection.selectedTargets, [.volume(slot: 0)])
    }

    func testHeldDifferentKindPressIsRejected() {
        var selection = MCUControlSelection()

        XCTAssertTrue(selection.beginPress(.pan(slot: 0)))
        XCTAssertFalse(selection.beginPress(.volume(slot: 1)))

        XCTAssertEqual(selection.selectedTargets, [.pan(slot: 0)])
        XCTAssertEqual(selection.heldTargets, [.pan(slot: 0)])
    }
}

final class RelativeGestureProcessorTests: XCTestCase {
    func testHorizontalFirstTouchDoesNotCreateDelta() {
        var processor = RelativeGestureProcessor()
        processor.begin(at: 100, timestamp: 1)

        let output = processor.move(
            to: 100,
            timestamp: 1.1,
            sensitivity: 12,
            profile: .balanced,
            direction: .positiveMovementIncreases
        )

        XCTAssertEqual(output?.midiDelta, 0)
    }

    func testHorizontalRightIncreasesAndLeftDecreases() {
        var rightProcessor = RelativeGestureProcessor()
        rightProcessor.begin(at: 100, timestamp: 1)
        let right = rightProcessor.move(
            to: 120,
            timestamp: 1.1,
            sensitivity: 12,
            profile: .balanced,
            direction: .positiveMovementIncreases
        )

        var leftProcessor = RelativeGestureProcessor()
        leftProcessor.begin(at: 100, timestamp: 1)
        let left = leftProcessor.move(
            to: 80,
            timestamp: 1.1,
            sensitivity: 12,
            profile: .balanced,
            direction: .positiveMovementIncreases
        )

        XCTAssertGreaterThan(right?.midiDelta ?? 0, 0)
        XCTAssertLessThan(left?.midiDelta ?? 0, 0)
    }

    func testFastProfileCreatesLargerDelta() {
        var preciseProcessor = RelativeGestureProcessor()
        preciseProcessor.begin(at: 0, timestamp: 1)
        let precise = preciseProcessor.move(
            to: 100,
            timestamp: 1.01,
            sensitivity: 12,
            profile: .precise,
            direction: .positiveMovementIncreases
        )

        var fastProcessor = RelativeGestureProcessor()
        fastProcessor.begin(at: 0, timestamp: 1)
        let fast = fastProcessor.move(
            to: 100,
            timestamp: 1.01,
            sensitivity: 12,
            profile: .fast,
            direction: .positiveMovementIncreases
        )

        XCTAssertGreaterThan(fast?.midiDelta ?? 0, precise?.midiDelta ?? 0)
    }

    func testRemainderAccumulatesSmallMovements() {
        var processor = RelativeGestureProcessor()
        processor.begin(at: 0, timestamp: 1)
        var total = 0

        for step in 1...20 {
            total += processor.move(
                to: Double(step) * 0.2,
                timestamp: 1 + Double(step) * 0.1,
                sensitivity: 2,
                profile: .precise,
                direction: .positiveMovementIncreases
            )?.midiDelta ?? 0
        }

        XCTAssertGreaterThan(total, 0)
    }
}

final class RelativeRangeScalerTests: XCTestCase {
    func testFullPadWidthMapsToFullPanRange() {
        var scaler = RelativeRangeScaler()

        XCTAssertEqual(scaler.scale(delta: 1_000, extent: 1_000, range: 127), 127)
        XCTAssertEqual(scaler.scale(delta: -1_000, extent: 1_000, range: 127), -127)
    }

    func testSmallPanMovementsAccumulate() {
        var scaler = RelativeRangeScaler()
        var total = 0

        for _ in 0..<10 {
            total += scaler.scale(delta: 1, extent: 100, range: 10)
        }

        XCTAssertEqual(total, 1)
    }
}
