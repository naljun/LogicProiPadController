import CoreMIDI
import SwiftUI

struct MCUPluginControllerView: View {
    @EnvironmentObject private var midiManager: MIDIManager
    @State private var stage = MCUPluginControllerStage.insertSelection
    @State private var sensitivity = 12.0
    @State private var accelerationProfile = AccelerationProfile.balanced

    var body: some View {
        VStack(spacing: 14) {
            statusSection
            navigationSection
            controllerHeader
            knobRow
            gestureSettings
            diagnosticSection
        }
        .onAppear { showInsertSelection() }
        .onChange(of: midiManager.isMCUInputConnected) { _, connected in
            if connected { showInsertSelection() }
        }
        .onChange(of: midiManager.selectedDestinationID) { _, _ in
            if midiManager.isMCUReady { showInsertSelection() }
        }
        .onDisappear { midiManager.restoreMCUMixerPan() }
    }

    private var statusSection: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(midiManager.isMCUReady ? Color.green : Color.orange)
                .frame(width: 10, height: 10)
            Text("MCU Plug-in Controller")
                .font(.headline)
            Text(midiManager.connectionDescription)
                .foregroundStyle(.secondary)
            Spacer()
            Picker("MIDI Output", selection: $midiManager.selectedDestinationID) {
                Text("Not selected").tag(MIDIEndpointRef?.none)
                ForEach(midiManager.destinations) { destination in
                    Text(destination.name).tag(Optional(destination.id))
                }
            }
            .frame(maxWidth: 280)
            Button("Refresh") { midiManager.refreshDestinations() }
        }
    }

    private var navigationSection: some View {
        HStack(spacing: 10) {
            Button {
                stage = .insertSelection
                midiManager.changeMCUPluginTrack(.previous)
            } label: {
                Label("Track", systemImage: "chevron.left")
            }
            Button {
                stage = .insertSelection
                midiManager.changeMCUPluginTrack(.next)
            } label: {
                Label("Track", systemImage: "chevron.right")
                    .labelStyle(.titleAndIcon)
            }

            Divider().frame(height: 24)

            if stage == .parameterEdit {
                Button("Inserts") { showInsertSelection() }
                Button {
                    midiManager.changeMCUPluginInsert(.previous)
                } label: {
                    Label("Insert", systemImage: "chevron.up")
                }
                Button {
                    midiManager.changeMCUPluginInsert(.next)
                } label: {
                    Label("Insert", systemImage: "chevron.down")
                }

                Divider().frame(height: 24)

                Button {
                    midiManager.changeMCUPluginPage(.previous)
                } label: {
                    Label("Page", systemImage: "chevron.left.2")
                }
                Button {
                    midiManager.changeMCUPluginPage(.next)
                } label: {
                    Label("Page", systemImage: "chevron.right.2")
                }
                Button("Name / Value") { midiManager.toggleMCUNameValue() }
            } else {
                Text("Select an Insert below")
                    .foregroundStyle(.secondary)
            }

            Spacer()
            if midiManager.isPluginTransitioning {
                ProgressView()
                    .controlSize(.small)
                Text("Switching MCU view…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.bordered)
        .disabled(!midiManager.isMCUReady || midiManager.isPluginTransitioning)
    }

    private var controllerHeader: some View {
        Text(headerText)
            .font(.subheadline.monospaced())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var knobRow: some View {
        HStack(spacing: 10) {
            ForEach(midiManager.pluginControllerState.parameters) { parameter in
                if stage == .insertSelection {
                    MCUPluginInsertCard(
                        parameter: parameter,
                        isEnabled: isSelectableInsert(parameter),
                        onSelect: {
                            stage = .parameterEdit
                            midiManager.selectMCUPluginInsert(slot: parameter.slot)
                        }
                    )
                } else {
                    MCUPluginKnobCard(
                        parameter: parameter,
                        isEnabled: midiManager.isMCUReady && !midiManager.isPluginTransitioning,
                        sensitivity: sensitivity,
                        accelerationProfile: accelerationProfile,
                        onDelta: { midiManager.adjustMCUPluginParameter(slot: parameter.slot, delta: $0) },
                        onPush: { midiManager.pushMCUPluginParameter(slot: parameter.slot) }
                    )
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var gestureSettings: some View {
        HStack(spacing: 18) {
            Text("Sensitivity")
            Slider(value: $sensitivity, in: 2...30)
            Text(sensitivity, format: .number.precision(.fractionLength(0)))
                .frame(width: 30)
            Picker("Acceleration", selection: $accelerationProfile) {
                ForEach(AccelerationProfile.allCases) { profile in
                    Text(profile.title).tag(profile)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)
        }
    }

    private var diagnosticSection: some View {
        HStack(spacing: 28) {
            Text("RX: \(midiManager.lastMCUReceived)")
            Text("TX: \(midiManager.lastMCUSent)")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
    }

    private var headerText: String {
        let text = midiManager.pluginControllerState.headerText
        if !text.isEmpty { return text }
        return stage == .insertSelection
            ? "Waiting for Logic Insert names"
            : "Waiting for Logic parameter feedback"
    }

    private func isSelectableInsert(_ parameter: MCUPluginParameterState) -> Bool {
        let name = parameter.lowerText.trimmingCharacters(in: .whitespacesAndNewlines)
        return midiManager.isMCUReady && !name.isEmpty && name != "--"
    }

    private func showInsertSelection() {
        stage = .insertSelection
        midiManager.enterMCUPluginInsertSelection()
    }
}

private enum MCUPluginControllerStage: Equatable {
    case insertSelection
    case parameterEdit
}

private struct MCUPluginInsertCard: View {
    let parameter: MCUPluginParameterState
    let isEnabled: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 10) {
                Text(parameter.upperText.isEmpty ? "Insert \(parameter.slot + 1)" : parameter.upperText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 30))
                Text(parameter.lowerText.isEmpty ? "—" : parameter.lowerText)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                    .multilineTextAlignment(.center)
                Spacer()
                Text("Edit")
                    .font(.caption)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.teal.opacity(isEnabled ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

private struct MCUPluginKnobCard: View {
    let parameter: MCUPluginParameterState
    let isEnabled: Bool
    let sensitivity: Double
    let accelerationProfile: AccelerationProfile
    let onDelta: (Int) -> Void
    let onPush: () -> Void

    @State private var processor = RelativeGestureProcessor()
    @State private var isTouching = false

    var body: some View {
        VStack(spacing: 8) {
            Text(parameter.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            GeometryReader { geometry in
                ZStack {
                    Circle()
                        .stroke(.secondary.opacity(0.25), lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: parameter.normalizedRingPosition)
                        .stroke(.orange, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "arrow.up.and.down")
                        .font(.title2)
                        .foregroundStyle(isTouching ? .orange : .secondary)
                }
                .frame(width: min(geometry.size.width, geometry.size.height),
                       height: min(geometry.size.width, geometry.size.height))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Circle())
                .gesture(knobGesture)
            }
            .frame(minHeight: 110)

            Text(parameter.valueText.isEmpty ? "—" : parameter.valueText)
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            Button("Push", action: onPush)
                .buttonStyle(.bordered)
                .disabled(!isEnabled)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.indigo.opacity(isTouching ? 0.24 : 0.12), in: RoundedRectangle(cornerRadius: 16))
        .onDisappear { finishTouch() }
    }

    private var knobGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard isEnabled else { return }
                let timestamp = ProcessInfo.processInfo.systemUptime
                if !isTouching {
                    isTouching = true
                    processor.begin(at: value.location.y, timestamp: timestamp)
                    return
                }
                if let output = processor.move(
                    to: value.location.y,
                    timestamp: timestamp,
                    sensitivity: sensitivity,
                    profile: accelerationProfile,
                    direction: .negativeMovementIncreases
                ) {
                    onDelta(output.midiDelta)
                }
            }
            .onEnded { _ in finishTouch() }
    }

    private func finishTouch() {
        guard isTouching else { return }
        processor.end()
        isTouching = false
    }
}
