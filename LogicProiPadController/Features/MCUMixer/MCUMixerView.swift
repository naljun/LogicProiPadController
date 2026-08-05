import CoreMIDI
import SwiftUI

struct MCUMixerView: View {
    @EnvironmentObject private var midiManager: MIDIManager
    @State private var selectedControlTarget = MCUControlTarget.volume(slot: 0)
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
                Button {
                    midiManager.endMCUTouch()
                    selectedControlTarget = .volume(slot: channel.slot)
                    midiManager.selectMCUChannel(slot: channel.slot)
                } label: {
                    MCUChannelCard(
                        channel: channel,
                        isSelected: selectedControlTarget == .volume(slot: channel.slot)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(channel.trackName.isEmpty ? "Channel \(channel.slot + 1)" : channel.trackName)
                .accessibilityHint("Select this channel for relative swipe control")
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
            Text("Select a channel, then swipe below")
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
            channel: midiManager.mcuState.channels[selectedControlTarget.slot],
            sensitivity: sensitivity,
            accelerationProfile: accelerationProfile,
            onTouchBegan: {
                midiManager.beginMCUTouch(slot: selectedControlTarget.slot)
            },
            onDelta: { delta in
                midiManager.adjustMCUFader(slot: selectedControlTarget.slot, delta: delta)
            },
            onTouchEnded: {
                midiManager.endMCUTouch()
            }
        )
        .frame(minHeight: 150)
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

private struct MCUChannelCard: View {
    let channel: MCUChannelState
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 8) {
            Text(channel.trackName.isEmpty ? "CH \(channel.slot + 1)" : channel.trackName)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            GeometryReader { geometry in
                ZStack(alignment: .bottom) {
                    Capsule()
                        .fill(.secondary.opacity(0.15))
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
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(isSelected ? Color.indigo.opacity(0.18) : Color.secondary.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isSelected ? Color.indigo : Color.clear, lineWidth: 3)
        )
    }
}

private struct MCURelativeSwipePad: View {
    let channel: MCUChannelState
    let sensitivity: Double
    let accelerationProfile: AccelerationProfile
    let onTouchBegan: () -> Void
    let onDelta: (Int) -> Void
    let onTouchEnded: () -> Void

    @State private var processor = RelativeGestureProcessor()
    @State private var isTouching = false

    var body: some View {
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
                Text(channel.hasFeedback ? "Left decrease · Right increase" : "Waiting for Logic fader feedback")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .foregroundStyle(.white)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    guard channel.hasFeedback else { return }
                    let timestamp = ProcessInfo.processInfo.systemUptime

                    if !isTouching {
                        isTouching = true
                        processor.begin(at: value.location.x, timestamp: timestamp)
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
                        onDelta(output.midiDelta)
                    }
                }
                .onEnded { _ in
                    finishTouch()
                }
        )
        .onDisappear {
            finishTouch()
        }
        .accessibilityLabel("Relative MCU swipe pad")
        .accessibilityHint("Swipe left or right to adjust the selected channel")
    }

    private var title: String {
        let name = channel.trackName.isEmpty ? "Channel \(channel.slot + 1)" : channel.trackName
        return isTouching ? "Adjusting \(name)" : "\(name) Volume"
    }

    private func finishTouch() {
        guard isTouching else { return }
        processor.end()
        isTouching = false
        onTouchEnded()
    }
}
