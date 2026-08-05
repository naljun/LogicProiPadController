@preconcurrency import CoreMIDI
import Combine
import Foundation

struct MIDIDestination: Identifiable, Hashable {
    let id: MIDIEndpointRef
    let name: String
}

@MainActor
final class MIDIManager: ObservableObject {
    @Published private(set) var destinations: [MIDIDestination] = []
    @Published var selectedDestinationID: MIDIEndpointRef?

    private var client = MIDIClientRef()
    private var outputPort = MIDIPortRef()

    var selectedDestination: MIDIDestination? {
        destinations.first { $0.id == selectedDestinationID }
    }

    init() {
        MIDIClientCreateWithBlock("LogicProiPadController" as CFString, &client) {
            [weak self] _ in
            Task { @MainActor in
                self?.refreshDestinations()
            }
        }
        MIDIOutputPortCreate(client, "Relative Fader Output" as CFString, &outputPort)
        refreshDestinations()
    }

    deinit {
        if outputPort != 0 {
            MIDIPortDispose(outputPort)
        }
        if client != 0 {
            MIDIClientDispose(client)
        }
    }

    func refreshDestinations() {
        let previousSelection = selectedDestinationID
        destinations = (0..<MIDIGetNumberOfDestinations()).compactMap { index in
            let endpoint = MIDIGetDestination(index)
            guard endpoint != 0 else { return nil }
            return MIDIDestination(
                id: endpoint,
                name: Self.endpointName(endpoint)
            )
        }

        if let previousSelection,
           destinations.contains(where: { $0.id == previousSelection }) {
            selectedDestinationID = previousSelection
        } else {
            selectedDestinationID = destinations.first?.id
        }
    }

    func sendRelativeCC(controller: UInt8, delta: Int) {
        guard let destination = selectedDestinationID, delta != 0 else { return }

        let direction = delta > 0 ? 1 : -1
        var remaining = abs(delta)

        while remaining > 0 {
            let step = min(remaining, 63)
            let value = direction > 0 ? UInt8(step) : UInt8(128 - step)
            sendCC(controller: controller, value: value, to: destination)
            remaining -= step
        }
    }

    private func sendCC(
        controller: UInt8,
        value: UInt8,
        to destination: MIDIEndpointRef
    ) {
        var packetList = MIDIPacketList()
        let packet = MIDIPacketListInit(&packetList)
        let bytes: [UInt8] = [0xB0, controller, value]

        bytes.withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else { return }
            _ = MIDIPacketListAdd(
                &packetList,
                MemoryLayout<MIDIPacketList>.size,
                packet,
                0,
                buffer.count,
                baseAddress
            )
        }

        MIDISend(outputPort, destination, &packetList)
    }

    private static func endpointName(_ endpoint: MIDIEndpointRef) -> String {
        var value: Unmanaged<CFString>?
        let status = MIDIObjectGetStringProperty(
            endpoint,
            kMIDIPropertyDisplayName,
            &value
        )
        guard status == noErr, let value else {
            return "MIDI Destination \(endpoint)"
        }
        return value.takeRetainedValue() as String
    }
}
