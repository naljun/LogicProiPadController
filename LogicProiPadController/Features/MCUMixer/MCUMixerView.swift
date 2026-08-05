import CoreMIDI
import SwiftUI

struct MCUMixerView: View {
    @EnvironmentObject private var midiManager: MIDIManager
    @State private var controlSelection = MCUControlSelection()
    @State private var sensitivity = 12.0
    @State private var accelerationProfile = AccelerationProfile.balanced

    var body: some View {
        VStack(spacing: 16) {
            statusSection
            channelGrid
            bankControls
            swipePad
            controlsSection
            diagnosticSection
        }
    }

    private var statusSection: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)

            Text("MCU Network MIDI")
                .font(.headline)

            Text(statusText)
                .foregroundStyle(.secondary)

            Spacer()

            Picker("MIDI Output", selection: $midiManager.selectedDestinationID) {
                Text("Not selected").tag(MIDIEndpointRef?.none)
                ForEach(midiManager.destinations) { destination in
                    Text(destination.name).tag(Optional(destination.id))
                }
            }
            .frame(maxWidth: 300)

            Button("Refresh") {
                midiManager.refreshDestinations()
            }
        }
    }

    private var statusColor: Color {
        if midiManager.isMCUReady {
            return .green
        }
        return midiManager.isNetworkSessionEnabled ? .orange : .red
    }

    private var statusText: String {
        guard midiManager.isNetworkSessionEnabled else { return "Off" }
        guard midiManager.networkConnectionCount > 0 else { return "Waiting for Mac" }
        guard midiManager.isMCUInputConnected else { return "Waiting for input" }
        return midiManager.isMCUReady ? "Bidirectional" : "Select Network Session"
    }

    private var channelGrid: some View {
        HStack(spacing: 10) {
            ForEach(midiManager.mcuState.channels) { channel in
                MCUChannelStrip(
                    channel: channel,
                    selectedControlTargets: controlSelection.selectedTargets,
                    onPressBegan: beginCardPress,
                    onPressEnded: endCardPress
                )
                .accessibilityLabel(channel.trackName.isEmpty ? "Channel \(channel.slot + 1)" : channel.trackName)
                .accessibilityHint("Select pan or volume for relative swipe control")
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var bankControls: some View {
        HStack {
            Button {
                midiManager.changeMCUBank(.left)
            } label: {
                Label("Bank Left", systemImage: "chevron.left.2")
            }

            Spacer()
            Text("Select a control, then swipe below")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()

            Button {
                midiManager.changeMCUBank(.right)
            } label: {
                Label("Bank Right", systemImage: "chevron.right.2")
            }
        }
        .buttonStyle(.bordered)
    }

    private var swipePad: some View {
        MCURelativeSwipePad(
            title: swipePadTitle,
            isEnabled: selectedTargetsHaveFeedback,
            waitingText: swipePadWaitingText,
            controlKind: selectedControlKind ?? .volume,
            sensitivity: sensitivity,
            accelerationProfile: accelerationProfile,
            onTouchBegan: {
                if selectedControlKind == .volume {
                    midiManager.beginMCUTouch(slots: selectedSlots)
                }
            },
            onDelta: { delta in
                switch selectedControlKind {
                case .pan:
                    midiManager.adjustMCUPans(slots: selectedSlots, delta: delta)
                case .volume:
                    midiManager.adjustMCUFaders(slots: selectedSlots, delta: delta)
                case nil:
                    break
                }
            },
            onTouchEnded: {
                midiManager.endMCUTouch()
            }
        )
        .frame(minHeight: 150)
    }

    private var selectedControlKind: MCUControlKind? {
        controlSelection.selectedTargets.first?.kind
    }

    private var selectedSlots: Set<Int> {
        Set(controlSelection.selectedTargets.map(\.slot))
    }

    private var selectedTargetsHaveFeedback: Bool {
        selectedSlots.contains { slot in
            guard midiManager.mcuState.channels.indices.contains(slot) else { return false }
            let channel = midiManager.mcuState.channels[slot]
            return selectedControlKind == .pan ? channel.hasPanFeedback : channel.hasFeedback
        }
    }

    private var swipePadTitle: String {
        let control = selectedControlKind == .pan ? "Pan" : "Volume"
        if selectedSlots.count > 1 {
            return "\(selectedSlots.count) Channels · \(control)"
        }
        guard let slot = selectedSlots.first else { return "Select a control" }
        let channel = midiManager.mcuState.channels[slot]
        let name = channel.trackName.isEmpty ? "Channel \(slot + 1)" : channel.trackName
        return "\(name) · \(control)"
    }

    private var swipePadWaitingText: String {
        selectedControlKind == .pan ? "Waiting for Logic pan feedback" : "Waiting for Logic fader feedback"
    }

    private func beginCardPress(_ target: MCUControlTarget) {
        midiManager.endMCUTouch()

        guard controlSelection.beginPress(target) else { return }
        midiManager.selectMCUChannel(slot: target.slot)
    }

    private func endCardPress(_ target: MCUControlTarget) {
        controlSelection.endPress(target)
    }

    private var controlsSection: some View {
        HStack(spacing: 20) {
            Text("Sensitivity")
            Slider(value: $sensitivity, in: 2...30)
            Text(sensitivity, format: .number.precision(.fractionLength(0)))
                .frame(width: 32)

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
}

private struct MCUChannelStrip: View {
    let channel: MCUChannelState
    let selectedControlTargets: Set<MCUControlTarget>
    let onPressBegan: (MCUControlTarget) -> Void
    let onPressEnded: (MCUControlTarget) -> Void

    var body: some View {
        VStack(spacing: 8) {
            MCUPanCard(channel: channel)
                .frame(height: 76)
                .mcuControlPress(
                    target: .pan(slot: channel.slot),
                    isSelected: selectedControlTargets.contains(.pan(slot: channel.slot)),
                    onBegan: onPressBegan,
                    onEnded: onPressEnded
                )

            MCUVolumeCard(channel: channel)
                .mcuControlPress(
                    target: .volume(slot: channel.slot),
                    isSelected: selectedControlTargets.contains(.volume(slot: channel.slot)),
                    onBegan: onPressBegan,
                    onEnded: onPressEnded
                )

            Text(channel.trackName.isEmpty ? "CH \(channel.slot + 1)" : channel.trackName)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MCUPanCard: View {
    let channel: MCUChannelState

    var body: some View {
        VStack(spacing: 6) {
            Text("PAN")
                .font(.caption.weight(.semibold))
            HStack(spacing: 5) {
                Text("L")
                Circle()
                    .fill(channel.hasPanFeedback ? Color.orange : Color.gray)
                    .frame(width: 14, height: 14)
                    .offset(x: panOffset)
                Text("R")
            }
            .font(.caption2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var panOffset: CGFloat {
        CGFloat((Double(channel.panPosition ?? 6) / 11.0) - 0.5) * 28
    }
}

private struct MCUVolumeCard: View {
    let channel: MCUChannelState

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                ZStack(alignment: .bottom) {
                    Capsule().fill(.secondary.opacity(0.15))
                    Capsule()
                        .fill(channel.hasFeedback ? Color.indigo : Color.gray)
                        .frame(height: geometry.size.height * channel.normalizedFaderValue)
                }
            }
            .frame(width: 18)

            Text(channel.displayText.isEmpty ? (channel.hasFeedback ? "—" : "Waiting") : channel.displayText)
                .font(.caption.monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension View {
    func mcuControlPress(
        target: MCUControlTarget,
        isSelected: Bool,
        onBegan: @escaping (MCUControlTarget) -> Void,
        onEnded: @escaping (MCUControlTarget) -> Void
    ) -> some View {
        modifier(MCUControlPressModifier(
            target: target,
            isSelected: isSelected,
            onBegan: onBegan,
            onEnded: onEnded
        ))
    }
}

private struct MCUControlPressModifier: ViewModifier {
    let target: MCUControlTarget
    let isSelected: Bool
    let onBegan: (MCUControlTarget) -> Void
    let onEnded: (MCUControlTarget) -> Void
    @State private var isPressing = false

    func body(content: Content) -> some View {
        content
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected ? Color.indigo.opacity(0.18) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.indigo : Color.clear, lineWidth: 3)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isPressing else { return }
                        isPressing = true
                        onBegan(target)
                    }
                    .onEnded { _ in
                        finishPress()
                    }
            )
            .onDisappear { finishPress() }
    }

    private func finishPress() {
        guard isPressing else { return }
        isPressing = false
        onEnded(target)
    }
}

private struct MCURelativeSwipePad: View {
    let title: String
    let isEnabled: Bool
    let waitingText: String
    let controlKind: MCUControlKind
    let sensitivity: Double
    let accelerationProfile: AccelerationProfile
    let onTouchBegan: () -> Void
    let onDelta: (Int) -> Void
    let onTouchEnded: () -> Void

    @State private var processor = RelativeGestureProcessor()
    @State private var panScaler = RelativeRangeScaler()
    @State private var isTouching = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(
                        LinearGradient(
                            colors: [.indigo.opacity(0.82), .blue.opacity(0.52)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                VStack(spacing: 8) {
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 34, weight: .medium))
                    Text(title)
                        .font(.title3.weight(.semibold))
                    Text(isEnabled ? "Left decrease · Right increase" : waitingText)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .foregroundStyle(.white)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard isEnabled else { return }
                        let timestamp = ProcessInfo.processInfo.systemUptime

                        if !isTouching {
                            isTouching = true
                            processor.begin(at: value.location.x, timestamp: timestamp)
                            panScaler.reset()
                            onTouchBegan()
                            return
                        }

                        if let output = processor.move(
                            to: value.location.x,
                            timestamp: timestamp,
                            sensitivity: sensitivity,
                            profile: accelerationProfile,
                            direction: .positiveMovementIncreases
                        ) {
                            let delta = controlKind == .pan
                                ? panScaler.scale(delta: output.deltaY, extent: geometry.size.width, range: 127)
                                : output.midiDelta
                            onDelta(delta)
                        }
                    }
                    .onEnded { _ in
                        finishTouch()
                    }
            )
        }
        .onDisappear {
            finishTouch()
        }
        .accessibilityLabel("Relative MCU swipe pad")
        .accessibilityHint("Swipe left or right to adjust the selected channel")
    }

    private func finishTouch() {
        guard isTouching else { return }
        processor.end()
        panScaler.reset()
        isTouching = false
        onTouchEnded()
    }
}
