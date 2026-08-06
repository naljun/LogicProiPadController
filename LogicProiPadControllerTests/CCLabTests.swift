import XCTest
@testable import LogicProiPadController

final class GenericMIDIProtocolTests: XCTestCase {
    func testRelativeCCUsesSelectedChannelAndTwosComplement() throws {
        let address = try XCTUnwrap(MIDIMessageAddress(
            channel: 3,
            signal: .controlChange(controller: 11)
        ))

        XCTAssertEqual(GenericMIDIProtocol.relativeMessages(address: address, delta: 2), [
            [0xB2, 0x0B, 0x02]
        ])
        XCTAssertEqual(GenericMIDIProtocol.relativeMessages(address: address, delta: -2), [
            [0xB2, 0x0B, 0x7E]
        ])
    }

    func testPitchBendIncrementAlwaysReturnsToCenter() throws {
        let address = try XCTUnwrap(MIDIMessageAddress(channel: 16, signal: .pitchBend))

        XCTAssertEqual(GenericMIDIProtocol.relativeMessages(address: address, delta: 1), [
            [0xEF, 0x01, 0x40],
            [0xEF, 0x00, 0x40]
        ])
        XCTAssertEqual(GenericMIDIProtocol.relativeMessages(address: address, delta: -1), [
            [0xEF, 0x7F, 0x3F],
            [0xEF, 0x00, 0x40]
        ])
    }

    func testAbsoluteCCClampsValueAndUsesSelectedChannel() throws {
        let address = try XCTUnwrap(MIDIMessageAddress(
            channel: 4,
            signal: .controlChange(controller: 21)
        ))

        XCTAssertEqual(GenericMIDIProtocol.absoluteCCMessage(address: address, value: 96), [0xB3, 21, 96])
        XCTAssertEqual(GenericMIDIProtocol.absoluteCCMessage(address: address, value: -1), [0xB3, 21, 0])
        XCTAssertEqual(GenericMIDIProtocol.absoluteCCMessage(address: address, value: 200), [0xB3, 21, 127])
    }

    func testGenericFeedbackParsesRunningStatusAndPitchBend() {
        var parser = GenericMIDIParser()

        let feedback = parser.consume([
            0xB1, 0x01, 0x20,
            0x0B, 0x7F,
            0xE2, 0x00, 0x40
        ])

        XCTAssertEqual(feedback, [
            GenericMIDIFeedback(
                address: MIDIMessageAddress(channel: 2, signal: .controlChange(controller: 1))!,
                value: 32
            ),
            GenericMIDIFeedback(
                address: MIDIMessageAddress(channel: 2, signal: .controlChange(controller: 11))!,
                value: 127
            ),
            GenericMIDIFeedback(
                address: MIDIMessageAddress(channel: 3, signal: .pitchBend)!,
                value: 64
            )
        ])
    }
}

final class CCLabModelTests: XCTestCase {
    func testDefaultPresetMappings() {
        let preset = CCLabPreset.defaultPreset

        XCTAssertEqual(preset.assignment(for: .pad1).controller, 1)
        XCTAssertEqual(preset.assignment(for: .pad2).controller, 11)
        XCTAssertEqual(preset.assignment(for: .pad3).controller, 21)
        XCTAssertEqual(preset.assignment(for: .pad4).controller, 2)
        XCTAssertEqual(preset.assignment(for: .xAxis).controller, 1)
        XCTAssertEqual(preset.assignment(for: .yAxis).controller, 11)
        XCTAssertTrue(preset.assignments.allSatisfy { $0.channel == 1 && $0.releaseMode == .hold })
        XCTAssertTrue(preset.assignments.allSatisfy {
            $0.outputMode == .controllerAssignment && $0.initialValue == 64
        })
    }

    func testLegacyAssignmentDefaultsToControllerAssignmentOutput() throws {
        let assignment = CCLabPreset.defaultPreset.assignment(for: .pad1)
        let encoded = try JSONEncoder().encode(assignment)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "outputMode")
        object.removeValue(forKey: "initialValue")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(CCLabAssignment.self, from: legacyData)

        XCTAssertEqual(decoded.outputMode, .controllerAssignment)
        XCTAssertEqual(decoded.initialValue, 64)
    }

    func testReturnCurvesHaveStableBoundaries() {
        for curve in CCLabReturnCurve.allCases {
            XCTAssertEqual(curve.progress(0), 0)
            XCTAssertEqual(curve.progress(1), 1)
        }
    }

    func testInstrumentValueAccumulatesAndClamps() {
        XCTAssertEqual(CCLabInstrumentValueEngine.nextValue(current: 64, delta: 3), 67)
        XCTAssertEqual(CCLabInstrumentValueEngine.nextValue(current: 64, delta: -4), 60)
        XCTAssertEqual(CCLabInstrumentValueEngine.nextValue(current: 126, delta: 10), 127)
        XCTAssertEqual(CCLabInstrumentValueEngine.nextValue(current: 1, delta: -10), 0)
    }

    func testReturnDeltasReachTargetInBothDirections() {
        let increasing = CCLabReturnEngine.deltas(
            from: 20,
            to: 100,
            frameCount: 30,
            curve: .easeOut
        )
        let decreasing = CCLabReturnEngine.deltas(
            from: 100,
            to: 20,
            frameCount: 30,
            curve: .easeInOut
        )

        XCTAssertEqual(increasing.reduce(20, +), 100)
        XCTAssertEqual(decreasing.reduce(100, +), 20)
    }

    @MainActor
    func testPresetStorePersistsExplicitSaveAsAndRename() throws {
        let suiteName = "CCLabModelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = CCLabPresetStore(defaults: defaults)

        var assignment = store.draft.assignment(for: .pad1)
        assignment.channel = 4
        store.updateAssignment(assignment)
        XCTAssertTrue(store.isDirty)

        store.saveAs(name: "Synth")
        store.rename(to: "Lead")
        let reloaded = CCLabPresetStore(defaults: defaults)

        XCTAssertEqual(reloaded.draft.name, "Lead")
        XCTAssertEqual(reloaded.draft.assignment(for: .pad1).channel, 4)
    }
}
