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

    func testNoteMessageUsesChannelAndExplicitNoteOff() {
        XCTAssertEqual(
            GenericMIDIProtocol.noteMessage(channel: 3, note: 36, velocity: 100, isOn: true),
            [0x92, 36, 100]
        )
        XCTAssertEqual(
            GenericMIDIProtocol.noteMessage(channel: 3, note: 36, velocity: 100, isOn: false),
            [0x82, 36, 100]
        )
        XCTAssertNil(GenericMIDIProtocol.noteMessage(channel: 17, note: 36, velocity: 100, isOn: true))
    }

    func testNoteLearnParserAcceptsRunningStatusNoteOnOnly() {
        var parser = MIDINoteParser()

        XCTAssertEqual(parser.consume([0x91, 60, 0, 61, 90, 62, 100]), [
            MIDINoteEvent(channel: 2, note: 61, velocity: 90),
            MIDINoteEvent(channel: 2, note: 62, velocity: 100)
        ])
        XCTAssertEqual(parser.consume([0x81, 61, 0]), [])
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
        XCTAssertTrue(preset.assignments.allSatisfy { $0.outputMode == .instrument && $0.initialValue == 64 })
    }

    func testLegacyAssignmentDefaultsToInstrumentOutput() throws {
        let assignment = CCLabPreset.defaultPreset.assignment(for: .pad1)
        let encoded = try JSONEncoder().encode(assignment)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "outputMode")
        object.removeValue(forKey: "initialValue")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(CCLabAssignment.self, from: legacyData)

        XCTAssertEqual(decoded.outputMode, .instrument)
        XCTAssertEqual(decoded.initialValue, 64)
    }

    func testLegacyPresetDefaultsToXYAndEmptyKeyswitchGrid() throws {
        let preset = CCLabPreset.defaultPreset
        let encoded = try JSONEncoder().encode(preset)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "rightPanelMode")
        object.removeValue(forKey: "keyswitchGrid")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(CCLabPreset.self, from: legacyData)

        XCTAssertEqual(decoded.rightPanelMode, .xy)
        XCTAssertEqual(decoded.keyswitchGrid.rows, 2)
        XCTAssertEqual(decoded.keyswitchGrid.columns, 4)
        XCTAssertEqual(decoded.keyswitchGrid.cells.count, 16)
        XCTAssertTrue(decoded.keyswitchGrid.cells.allSatisfy { $0.note == nil })
    }

    func testKeyswitchGridResizePreservesHiddenCells() {
        var grid = KeyswitchGrid()
        var lastCell = grid.cells[15]
        lastCell.name = "Hidden"
        grid.update(lastCell)
        grid.rows = 1
        grid.columns = 1

        XCTAssertEqual(grid.visibleCells.count, 1)
        XCTAssertEqual(grid.cells[15].name, "Hidden")
    }

    func testKeyswitchToggleAndMomentaryLifecycleAlwaysRelease() {
        var lifecycle = KeyswitchNoteLifecycle()
        var toggle = KeyswitchCell.empty(index: 0)
        toggle.note = 24
        toggle.behavior = .toggle
        var key = KeyswitchCell.empty(index: 1)
        key.note = 25
        key.behavior = .key

        XCTAssertEqual(lifecycle.press(toggle), [
            KeyswitchNoteCommand(channel: 1, note: 24, velocity: 100, isOn: true)
        ])
        XCTAssertEqual(lifecycle.release(toggle), [])
        XCTAssertEqual(lifecycle.press(toggle), [
            KeyswitchNoteCommand(channel: 1, note: 24, velocity: 0, isOn: false)
        ])
        XCTAssertEqual(lifecycle.press(key).first?.isOn, true)
        XCTAssertEqual(lifecycle.release(key), [
            KeyswitchNoteCommand(channel: 1, note: 25, velocity: 0, isOn: false)
        ])

        _ = lifecycle.press(toggle)
        _ = lifecycle.press(key)
        let released = lifecycle.releaseAll()
        XCTAssertEqual(Set(released.map(\.note)), Set([24, 25]))
        XCTAssertTrue(released.allSatisfy { !$0.isOn && $0.velocity == 0 })
        XCTAssertTrue(lifecycle.activeCellIDs.isEmpty)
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
        store.updateRightPanelMode(.keyswitchGrid)
        var cell = store.draft.keyswitchGrid.cells[0]
        cell.note = 24
        store.updateKeyswitchCell(cell)
        XCTAssertTrue(store.isDirty)

        store.saveAs(name: "Synth")
        store.rename(to: "Lead")
        let reloaded = CCLabPresetStore(defaults: defaults)

        XCTAssertEqual(reloaded.draft.name, "Lead")
        XCTAssertEqual(reloaded.draft.assignment(for: .pad1).channel, 4)
        XCTAssertEqual(reloaded.draft.rightPanelMode, .keyswitchGrid)
        XCTAssertEqual(reloaded.draft.keyswitchGrid.cells[0].note, 24)
    }
}

final class RelativeXYGestureProcessorTests: XCTestCase {
    func testFirstTouchDoesNotCreateOutput() {
        var processor = RelativeXYGestureProcessor()

        XCTAssertNil(processor.move(
            x: 100,
            y: 100,
            timestamp: 1,
            xSensitivity: 0.08,
            xProfile: .balanced,
            ySensitivity: 0.08,
            yProfile: .balanced
        ))
    }

    func testDiagonalAndAxisMovementUseSameVectorSpeedGain() throws {
        var axisProcessor = RelativeXYGestureProcessor()
        axisProcessor.begin(x: 0, y: 0, timestamp: 1)
        let axis = try XCTUnwrap(axisProcessor.move(
            x: 100,
            y: 0,
            timestamp: 1.1,
            xSensitivity: 0.08,
            xProfile: .balanced,
            ySensitivity: 0.08,
            yProfile: .balanced
        ))

        let diagonalComponent = 100 / sqrt(2.0)
        var diagonalProcessor = RelativeXYGestureProcessor()
        diagonalProcessor.begin(x: 0, y: 0, timestamp: 1)
        let diagonal = try XCTUnwrap(diagonalProcessor.move(
            x: diagonalComponent,
            y: diagonalComponent,
            timestamp: 1.1,
            xSensitivity: 0.08,
            xProfile: .balanced,
            ySensitivity: 0.08,
            yProfile: .balanced
        ))

        XCTAssertEqual(diagonal.velocity, axis.velocity, accuracy: 0.001)
        XCTAssertEqual(diagonal.xSpeedGain, axis.xSpeedGain, accuracy: 0.001)
        XCTAssertEqual(diagonal.ySpeedGain, axis.ySpeedGain, accuracy: 0.001)
    }

    func testHorizontalMovementMatchesExistingOneAxisProcessor() throws {
        var oneAxisProcessor = RelativeGestureProcessor()
        oneAxisProcessor.begin(at: 0, timestamp: 1)
        let oneAxis = try XCTUnwrap(oneAxisProcessor.move(
            to: 100,
            timestamp: 1.1,
            sensitivity: 0.08,
            profile: .balanced,
            direction: .positiveMovementIncreases
        ))

        var xyProcessor = RelativeXYGestureProcessor()
        xyProcessor.begin(x: 0, y: 0, timestamp: 1)
        let xy = try XCTUnwrap(xyProcessor.move(
            x: 100,
            y: 0,
            timestamp: 1.1,
            xSensitivity: 0.08,
            xProfile: .balanced,
            ySensitivity: 0.08,
            yProfile: .balanced
        ))

        XCTAssertEqual(xy.xMIDIDelta, oneAxis.midiDelta)
        XCTAssertEqual(xy.yMIDIDelta, 0)
    }

    func testDiagonalOutputPreservesAxisComponentsAndDirections() throws {
        var processor = RelativeXYGestureProcessor()
        processor.begin(x: 0, y: 0, timestamp: 1)

        let output = try XCTUnwrap(processor.move(
            x: 60,
            y: 80,
            timestamp: 1.1,
            xSensitivity: 1,
            xProfile: .precise,
            ySensitivity: 1,
            yProfile: .precise
        ))

        XCTAssertEqual(output.xMIDIDelta, 90)
        XCTAssertEqual(output.yMIDIDelta, -120)
        XCTAssertEqual(Double(output.xMIDIDelta) / Double(-output.yMIDIDelta), 0.75, accuracy: 0.001)
    }
}
