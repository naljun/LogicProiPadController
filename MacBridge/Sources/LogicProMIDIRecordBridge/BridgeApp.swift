import AppKit
import SwiftUI

@main
struct BridgeApp: App {
    @StateObject private var bridge = MIDIBridge()

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            BridgeMenuView()
                .environmentObject(bridge)
        } label: {
            Label("iPad Controller Bridge", systemImage: bridge.isUSBConnected ? "cable.connector" : "cable.connector.slash")
        }
        .menuBarExtraStyle(.window)
    }
}

private struct BridgeMenuView: View {
    @EnvironmentObject private var bridge: MIDIBridge

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("iPad Controller Bridge")
                .font(.headline)

            statusRow("USB iPad", value: bridge.usbStatus)
            statusRow("Network MIDI", value: bridge.networkStatus)
            statusRow("MCU To Logic", value: bridge.mcuToLogicStatus)
            statusRow("MCU From Logic", value: bridge.mcuFromLogicStatus)
            statusRow("Instrument To Logic", value: bridge.instrumentToLogicStatus)

            Divider()

            Text("Last event: \(bridge.lastEvent)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            DisclosureGroup("MIDI Diagnostics") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Network session: \(bridge.networkSessionDiagnostics)")
                    Text("Last input: \(bridge.lastObservedInput)")

                    Divider()

                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(bridge.endpointDiagnostics.enumerated()), id: \.offset) { _, endpoint in
                                Text(endpoint)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 180)

                    Button("Copy Diagnostics") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(bridge.diagnosticReport, forType: .string)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            HStack {
                Button("Refresh") { bridge.refresh() }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 480)
    }

    private func statusRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(value == "Ready" || value == "Connected" ? .green : .secondary)
        }
    }
}
