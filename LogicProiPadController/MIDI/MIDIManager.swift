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
    @Published private(set) var isNetworkSessionEnabled = false
    @Published private(set) var networkConnectionCount = 0

    private var client = MIDIClientRef()
    private var outputPort = MIDIPortRef()
    private let networkSession = MIDINetworkSession.default()
    private var networkSessionCancellable: AnyCancellable?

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

        networkSessionCancellable = NotificationCenter.default.publisher(
            for: Notification.Name(MIDINetworkNotificationSessionDidChange)
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            Task { @MainActor in
                self?.refreshNetworkState()
            }
        }

        setNetworkSessionEnabled(true)
    }

    deinit {
        networkSession.isEnabled = false
        if outputPort != 0 {
            MIDIPortDispose(outputPort)
        }
        if client != 0 {
            MIDIClientDispose(client)
        }
    }

    func setNetworkSessionEnabled(_ isEnabled: Bool) {
        networkSession.connectionPolicy = .anyone
        networkSession.isEnabled = isEnabled
        refreshNetworkState()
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
        } else if networkSession.isEnabled,
                  destinations.contains(where: { $0.id == networkSession.destinationEndpoint() }) {
            selectedDestinationID = networkSession.destinationEndpoint()
        } else {
            selectedDestinationID = destinations.first?.id
        }
    }

    func sendRelativeCC(controller: UInt8, delta: Int) {
        guard let destination = selectedDestinationID, delta != 0 else { return }
        guard destination != networkSession.destinationEndpoint()
                || networkSession.isEnabled else { return }

        for value in RelativeMIDIEncoder.values(for: delta) {
            sendCC(controller: controller, value: value, to: destination)
        }
    }

    private func refreshNetworkState() {
        isNetworkSessionEnabled = networkSession.isEnabled
        networkConnectionCount = networkSession.connections().count
        refreshDestinations()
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
