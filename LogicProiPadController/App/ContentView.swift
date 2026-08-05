import CoreMIDI
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var midiManager: MIDIManager
    @State private var sensitivity: Double = 0.08
    @State private var accelerationProfile: AccelerationProfile = .balanced
    @State private var diagnostic = FaderDiagnostic.empty
    @State private var appMode = AppMode.mcuMixer

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Picker("Mode", selection: $appMode) {
                    ForEach(AppMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if appMode == .mcuMixer {
                    MCUMixerView()
                } else {
                    networkStatusSection
                    connectionSection

                    RelativeFaderView(
                        sensitivity: sensitivity,
                        accelerationProfile: accelerationProfile
                    ) { output in
                        diagnostic = FaderDiagnostic(output: output)
                        midiManager.sendRelativeCC(
                            controller: 20,
                            delta: output.midiDelta
                        )
                    }

                    diagnosticSection
                    controlsSection
                }
            }
            .padding(24)
            .navigationTitle(appMode.title)
        }
    }

    private var networkStatusSection: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(networkStatusColor)
                .frame(width: 10, height: 10)

            Text("Network MIDI")
                .font(.headline)

            Text(networkStatusText)
                .foregroundStyle(.secondary)

            Spacer()
        }
    }

    private var networkStatusColor: Color {
        if midiManager.networkConnectionCount > 0 {
            return .green
        }
        return midiManager.isNetworkSessionEnabled ? .orange : .red
    }

    private var networkStatusText: String {
        guard midiManager.isNetworkSessionEnabled else { return "Off" }
        guard midiManager.networkConnectionCount > 0 else { return "Waiting for Mac" }
        return "\(midiManager.networkConnectionCount) host connected"
    }

    private var connectionSection: some View {
        HStack {
            Circle()
                .fill(midiManager.selectedDestination == nil ? .orange : .green)
                .frame(width: 10, height: 10)

            Picker("MIDI Output", selection: $midiManager.selectedDestinationID) {
                Text("Not selected").tag(MIDIEndpointRef?.none)
                ForEach(midiManager.destinations) { destination in
                    Text(destination.name).tag(Optional(destination.id))
                }
            }

            Button("Refresh") {
                midiManager.refreshDestinations()
            }
        }
    }

    private var diagnosticSection: some View {
        HStack(spacing: 28) {
            DiagnosticValue(title: "Delta Y", value: diagnostic.deltaText)
            DiagnosticValue(title: "Velocity", value: diagnostic.velocityText)
            DiagnosticValue(title: "Gain", value: diagnostic.gainText)
            DiagnosticValue(title: "MIDI", value: diagnostic.midiText)
        }
        .monospacedDigit()
    }

    private var controlsSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Sensitivity")
                Slider(value: $sensitivity, in: 0.02...0.20)
                Text(sensitivity, format: .number.precision(.fractionLength(2)))
                    .frame(width: 42)
            }

            Picker("Acceleration", selection: $accelerationProfile) {
                ForEach(AccelerationProfile.allCases) { profile in
                    Text(profile.title).tag(profile)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}

private enum AppMode: String, CaseIterable, Identifiable {
    case mcuMixer
    case ccLab

    var id: Self { self }

    var title: String {
        switch self {
        case .mcuMixer: "MCU Mixer"
        case .ccLab: "CC Lab"
        }
    }
}

private struct DiagnosticValue: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FaderDiagnostic {
    let deltaText: String
    let velocityText: String
    let gainText: String
    let midiText: String

    static let empty = FaderDiagnostic(
        deltaText: "0.0",
        velocityText: "0",
        gainText: "0.00",
        midiText: "—"
    )

    init(output: RelativeFaderOutput) {
        deltaText = output.deltaY.formatted(.number.precision(.fractionLength(1)))
        velocityText = output.velocity.formatted(.number.precision(.fractionLength(0)))
        gainText = output.speedGain.formatted(.number.precision(.fractionLength(2)))
        midiText = output.midiDelta == 0 ? "—" : "\(output.midiDelta)"
    }

    private init(
        deltaText: String,
        velocityText: String,
        gainText: String,
        midiText: String
    ) {
        self.deltaText = deltaText
        self.velocityText = velocityText
        self.gainText = gainText
        self.midiText = midiText
    }
}
