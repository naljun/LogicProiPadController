@preconcurrency import CoreMIDI
import BridgeProtocol
import Foundation

@MainActor
final class MIDIBridge: ObservableObject {
    @Published private(set) var isUSBConnected = false
    @Published private(set) var usbStatus = "Disconnected"
    @Published private(set) var mcuToLogicStatus = "Unavailable"
    @Published private(set) var mcuFromLogicStatus = "Unavailable"
    @Published private(set) var instrumentToLogicStatus = "Unavailable"
    @Published private(set) var lastEvent = "Started"

    private var client = MIDIClientRef()
    private var usbInputPort = MIDIPortRef()
    private var usbOutputPort = MIDIPortRef()
    private var connectedUSBSource = MIDIEndpointRef()
    private var usbDestination = MIDIEndpointRef()

    private var mcuToLogic = MIDIEndpointRef()
    private var mcuFromLogic = MIDIEndpointRef()
    private var instrumentToLogic = MIDIEndpointRef()
    private var frameDecoder = BridgeFrameStreamDecoder()

    init() {
        createClient()
        createVirtualEndpoints()
        refresh()
    }

    deinit {
        if connectedUSBSource != 0, usbInputPort != 0 {
            MIDIPortDisconnectSource(usbInputPort, connectedUSBSource)
        }
        [mcuToLogic, mcuFromLogic, instrumentToLogic]
            .filter { $0 != 0 }
            .forEach { MIDIEndpointDispose($0) }
        if usbInputPort != 0 { MIDIPortDispose(usbInputPort) }
        if usbOutputPort != 0 { MIDIPortDispose(usbOutputPort) }
        if client != 0 { MIDIClientDispose(client) }
    }

    func refresh() {
        reconnectUSBEndpoints()
    }

    private func createClient() {
        let status = MIDIClientCreateWithBlock("iPad Controller Bridge" as CFString, &client) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        guard status == noErr else {
            lastEvent = "MIDI client error \(status)"
            return
        }

        MIDIInputPortCreateWithBlock(client, "iPad USB Input" as CFString, &usbInputPort) { [weak self] packetList, _ in
            let bytes = Self.bytes(packetList)
            Task { @MainActor in self?.routeUSBBytes(bytes) }
        }
        MIDIOutputPortCreate(client, "iPad USB Output" as CFString, &usbOutputPort)
    }

    private func createVirtualEndpoints() {
        guard client != 0 else { return }

        if MIDISourceCreate(client, "iPad Controller MCU To Logic" as CFString, &mcuToLogic) == noErr {
            setUniqueID(0x4C_50_01, endpoint: mcuToLogic)
            mcuToLogicStatus = "Ready"
        }

        let feedbackBlock: MIDIReadBlock = { [weak self] packetList, _ in
            let bytes = Self.bytes(packetList)
            Task { @MainActor in self?.sendToUSB(lane: .mcu, payload: bytes) }
        }
        if MIDIDestinationCreateWithBlock(
            client,
            "iPad Controller MCU From Logic" as CFString,
            &mcuFromLogic,
            feedbackBlock
        ) == noErr {
            setUniqueID(0x4C_50_02, endpoint: mcuFromLogic)
            mcuFromLogicStatus = "Ready"
        }

        if MIDISourceCreate(client, "iPad Controller Instrument To Logic" as CFString, &instrumentToLogic) == noErr {
            setUniqueID(0x4C_50_03, endpoint: instrumentToLogic)
            instrumentToLogicStatus = "Ready"
        }
    }

    private func reconnectUSBEndpoints() {
        let source = endpoint(named: "iPad", isSource: true)
        let destination = endpoint(named: "iPad", isSource: false)

        if connectedUSBSource != 0, connectedUSBSource != source {
            MIDIPortDisconnectSource(usbInputPort, connectedUSBSource)
            connectedUSBSource = 0
        }
        if source != 0, connectedUSBSource == 0,
           MIDIPortConnectSource(usbInputPort, source, nil) == noErr {
            connectedUSBSource = source
        }

        usbDestination = destination
        isUSBConnected = connectedUSBSource != 0 && usbDestination != 0
        usbStatus = isUSBConnected ? "Connected" : "Disconnected"
        lastEvent = isUSBConnected ? "USB iPad connected" : "Waiting for USB iPad"
    }

    private func routeUSBBytes(_ bytes: [UInt8]) {
        for frame in frameDecoder.consume(bytes) {
            switch frame.lane {
            case .mcu:
                publish(frame.payload, from: mcuToLogic)
                lastEvent = "USB MCU → Logic · \(frame.payload.count) bytes"
            case .instrument:
                publish(frame.payload, from: instrumentToLogic)
                lastEvent = "USB Instrument → Logic · \(frame.payload.count) bytes"
            }
        }
    }

    private func sendToUSB(lane: BridgeLane, payload: [UInt8]) {
        guard usbDestination != 0,
              let bytes = BridgeFrameCodec.encode(lane: lane, payload: payload) else { return }
        send(bytes, to: usbDestination)
        lastEvent = "Logic MCU → USB · \(payload.count) bytes"
    }

    private func publish(_ bytes: [UInt8], from source: MIDIEndpointRef) {
        guard source != 0 else { return }
        var packetList = makePacketList(bytes)
        MIDIReceived(source, &packetList)
    }

    private func send(_ bytes: [UInt8], to destination: MIDIEndpointRef) {
        var packetList = makePacketList(bytes)
        MIDISend(usbOutputPort, destination, &packetList)
    }

    private func makePacketList(_ bytes: [UInt8]) -> MIDIPacketList {
        var packetList = MIDIPacketList()
        let packet = MIDIPacketListInit(&packetList)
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
        return packetList
    }

    private func endpoint(named name: String, isSource: Bool) -> MIDIEndpointRef {
        let count = isSource ? MIDIGetNumberOfSources() : MIDIGetNumberOfDestinations()
        for index in 0..<count {
            let endpoint = isSource ? MIDIGetSource(index) : MIDIGetDestination(index)
            if endpoint != 0, Self.endpointName(endpoint) == name {
                return endpoint
            }
        }
        return 0
    }

    private func setUniqueID(_ id: Int32, endpoint: MIDIEndpointRef) {
        MIDIObjectSetIntegerProperty(endpoint, kMIDIPropertyUniqueID, id)
    }

    nonisolated private static func bytes(_ packetList: UnsafePointer<MIDIPacketList>) -> [UInt8] {
        var packet = packetList.pointee.packet
        var result: [UInt8] = []
        for _ in 0..<packetList.pointee.numPackets {
            let bytes = withUnsafeBytes(of: packet.data) {
                Array($0.prefix(Int(packet.length)))
            }
            result.append(contentsOf: bytes)
            packet = MIDIPacketNext(&packet).pointee
        }
        return result
    }

    nonisolated private static func endpointName(_ endpoint: MIDIEndpointRef) -> String {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &value) == noErr,
              let value else { return "" }
        return value.takeRetainedValue() as String
    }
}
