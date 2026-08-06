import SwiftUI

struct OSCLabView: View {
    @EnvironmentObject private var oscManager: OSCManager
    @State private var processor = RelativeGestureProcessor()
    @State private var isTouching = false
    @State private var sensitivity = 0.08
    @State private var accelerationProfile = AccelerationProfile.balanced
    @State private var host = ""
    @State private var logicPort = 9_000
    @State private var feedbackPort = 9_001

    var body: some View {
        VStack(spacing: 14) {
            connectionSection
            HStack(spacing: 14) {
                volumePad
                    .frame(maxWidth: .infinity)
                setupGuide
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            controlsSection
            diagnosticSection
        }
        .onAppear {
            host = oscManager.host
            logicPort = oscManager.logicPort
            feedbackPort = oscManager.feedbackPort
        }
        .onDisappear { finishTouch() }
    }

    private var connectionSection: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(oscManager.isReady ? Color.green : Color.orange)
                .frame(width: 10, height: 10)
            Text(oscManager.isReady ? "OSC UDP ready" : "OSC UDP waiting")
                .font(.headline)

            TextField("Mac host", text: $host)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: 220)
            TextField("Logic port", value: $logicPort, format: .number)
                .keyboardType(.numberPad)
                .frame(width: 100)
            TextField("Feedback port", value: $feedbackPort, format: .number)
                .keyboardType(.numberPad)
                .frame(width: 110)
            Button("Apply") {
                finishTouch()
                oscManager.applySettings(
                    host: host,
                    logicPort: logicPort,
                    feedbackPort: feedbackPort
                )
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var volumePad: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(.purple.opacity(isTouching ? 0.30 : 0.17))
                if let value = oscManager.volumeValue {
                    Rectangle()
                        .fill(.orange)
                        .frame(height: 3)
                        .offset(y: markerOffset(value: value, height: geometry.size.height))
                }
                VStack(spacing: 8) {
                    Text(oscManager.label)
                        .font(.title2.bold())
                    Text(OSCManager.volumePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "arrow.up.and.down")
                        .font(.system(size: 42))
                    Text("Relative OSC Volume")
                        .font(.headline)
                    Spacer()
                    Text(oscManager.volumeValue.map(String.init) ?? "?")
                        .font(.largeTitle.monospacedDigit())
                    Text(oscManager.valueString)
                        .font(.headline.monospaced())
                        .foregroundStyle(.secondary)
                }
                .padding(18)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let timestamp = ProcessInfo.processInfo.systemUptime
                        if !isTouching {
                            isTouching = true
                            processor.begin(at: value.location.y, timestamp: timestamp)
                            oscManager.sendTouch(true)
                            return
                        }
                        if let output = processor.move(
                            to: value.location.y,
                            timestamp: timestamp,
                            sensitivity: sensitivity,
                            profile: accelerationProfile,
                            direction: .negativeMovementIncreases
                        ) {
                            oscManager.sendVolumeDelta(output.midiDelta)
                        }
                    }
                    .onEnded { _ in finishTouch() }
            )
        }
    }

    private var setupGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Logic OSC Assignment")
                .font(.title2.bold())
            Text("1. Disable the Mackie Control Network input.")
            Text("2. Open Controller Assignments and enable Learn.")
            Text("3. Move this pad to learn the selected track Volume.")
            Text("4. In Expert View, select OSC and set Mode to Relative.")
            Divider()
            pathRow("Value", OSCManager.volumePath)
            pathRow("Touch/Release", OSCManager.touchPath)
            pathRow("Label", OSCManager.labelPath)
            pathRow("Value String", OSCManager.valueStringPath)
            Text("Set Logic OSC output to this iPad on UDP port \(feedbackPort).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(18)
        .background(.gray.opacity(0.10), in: RoundedRectangle(cornerRadius: 22))
    }

    private func pathRow(_ title: String, _ path: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(path).font(.caption.monospaced()).textSelection(.enabled)
        }
    }

    private var controlsSection: some View {
        HStack(spacing: 18) {
            Text("Sensitivity")
            Slider(value: $sensitivity, in: 0.02...0.20)
            Text(sensitivity, format: .number.precision(.fractionLength(2)))
                .frame(width: 38)
            Picker("Acceleration", selection: $accelerationProfile) {
                ForEach(AccelerationProfile.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)
        }
    }

    private var diagnosticSection: some View {
        HStack(spacing: 20) {
            Text("TX: \(oscManager.lastSent)")
            Text("RX: \(oscManager.lastReceived)")
            Text("Error: \(oscManager.lastError)")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
    }

    private func markerOffset(value: Int, height: CGFloat) -> CGFloat {
        let usableHeight = max(height - 48, 1)
        return usableHeight / 2 - CGFloat(value) / 127 * usableHeight
    }

    private func finishTouch() {
        guard isTouching else { return }
        processor.end()
        isTouching = false
        oscManager.sendTouch(false)
    }
}
