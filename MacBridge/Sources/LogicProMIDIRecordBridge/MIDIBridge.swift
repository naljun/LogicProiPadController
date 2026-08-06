@preconcurrency import CoreMIDI
import BridgeProtocol
import Foundation

@MainActor
final class MIDIBridge: ObservableObject {
    @Published private(set) var isUSBConnected = false
    @Published private(set) var usbStatus = "Disconnected"
    @Published private(set) var networkStatus = "Disconnected"
    @Published private(set) var mcuToLogicStatus = "Unavailable"
    @Published private(set) var mcuFromLogicStatus = "Unavailable"
    @Published private(set) var instrumentToLogicStatus = "Unavailable"
    @Published private(set) var lastEvent = "Started"
    @Published private(set) var lastObservedInput = "No diagnostic MIDI input"
    @Published private(set) var networkSessionDiagnostics = "Unavailable"
    @Published private(set) var endpointDiagnostics: [String] = []

    private var client = MIDIClientRef()
    private var usbInputPort = MIDIPortRef()
    private var usbOutputPort = MIDIPortRef()
    private var networkInputPort = MIDIPortRef()
    private var diagnosticInputPort = MIDIPortRef()
    private var connectedUSBSource = MIDIEndpointRef()
    private var usbDestination = MIDIEndpointRef()
    private var connectedNetworkSource = MIDIEndpointRef()
    private var networkDestination = MIDIEndpointRef()
    private var connectedDiagnosticSources: Set<MIDIEndpointRef> = []
    private let networkSession = MIDINetworkSession.default()

    private var mcuToLogic = MIDIEndpointRef()
    private var mcuFromLogic = MIDIEndpointRef()
    private var instrumentToLogic = MIDIEndpointRef()
    private var frameDecoder = BridgeFrameStreamDecoder()
    private var networkFrameDecoder = BridgeFrameStreamDecoder()
    private var lastNetworkPeerSeen: Date?
    private var handshakeTimer: Timer?

    init() {
        createClient()
        createVirtualEndpoints()
        refresh()
        handshakeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sendHandshakes() }
        }
    }

    deinit {
        if connectedUSBSource != 0, usbInputPort != 0 {
            MIDIPortDisconnectSource(usbInputPort, connectedUSBSource)
        }
        if connectedNetworkSource != 0, networkInputPort != 0 {
            MIDIPortDisconnectSource(networkInputPort, connectedNetworkSource)
        }
        if diagnosticInputPort != 0 {
            for source in connectedDiagnosticSources {
                MIDIPortDisconnectSource(diagnosticInputPort, source)
            }
        }
        handshakeTimer?.invalidate()
        [mcuToLogic, mcuFromLogic, instrumentToLogic]
            .filter { $0 != 0 }
            .forEach { MIDIEndpointDispose($0) }
        if usbInputPort != 0 { MIDIPortDispose(usbInputPort) }
        if usbOutputPort != 0 { MIDIPortDispose(usbOutputPort) }
        if networkInputPort != 0 { MIDIPortDispose(networkInputPort) }
        if diagnosticInputPort != 0 { MIDIPortDispose(diagnosticInputPort) }
        if client != 0 { MIDIClientDispose(client) }
    }

    func refresh() {
        reconnectUSBEndpoints()
        refreshDiagnostics()
        reconnectDiagnosticSources()
    }

    var diagnosticReport: String {
        ([
            "Network session: \(networkSessionDiagnostics)",
            "Last input: \(lastObservedInput)"
        ] + endpointDiagnostics).joined(separator: "\n")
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
        MIDIInputPortCreateWithBlock(client, "Network MIDI Input" as CFString, &networkInputPort) { [weak self] packetList, _ in
            let bytes = Self.bytes(packetList)
            Task { @MainActor in self?.routeNetworkBytes(bytes) }
        }
        MIDIInputPortCreateWithBlock(client, "MIDI Diagnostic Input" as CFString, &diagnosticInputPort) { [weak self] packetList, sourceRefCon in
            let bytes = Self.bytes(packetList)
            let source = sourceRefCon.map {
                MIDIEndpointRef(UInt(bitPattern: $0))
            } ?? 0
            Task { @MainActor in self?.observeDiagnosticInput(bytes, source: source) }
        }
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
        reconnectNetworkEndpoints()
        sendHandshakes()
    }

    private func routeUSBBytes(_ bytes: [UInt8]) {
        for frame in frameDecoder.consume(bytes) {
            switch frame.lane {
            case .control:
                break
            case .mcu:
                publish(frame.payload, from: mcuToLogic)
                lastEvent = "USB MCU → Logic · \(frame.payload.count) bytes"
            case .instrument:
                publish(frame.payload, from: instrumentToLogic)
                lastEvent = "USB Instrument → Logic · \(frame.payload.count) bytes"
            }
        }
    }

    private func routeNetworkBytes(_ bytes: [UInt8]) {
        for frame in networkFrameDecoder.consume(bytes) {
            lastNetworkPeerSeen = Date()
            refreshNetworkStatus()
            switch frame.lane {
            case .control:
                if frame.payload == BridgeProtocolConstants.handshakeAcknowledgementPayload {
                    lastEvent = "Network iPad handshake acknowledged"
                }
            case .mcu:
                publish(frame.payload, from: mcuToLogic)
                lastEvent = "Network MCU → Logic · \(frame.payload.count) bytes"
            case .instrument:
                publish(frame.payload, from: instrumentToLogic)
                lastEvent = "Network Instrument → Logic · \(frame.payload.count) bytes"
            }
        }
    }

    private func sendToUSB(lane: BridgeLane, payload: [UInt8]) {
        guard let bytes = BridgeFrameCodec.encode(lane: lane, payload: payload) else { return }
        if isUSBConnected {
            send(bytes, to: usbDestination)
            lastEvent = "Logic MCU → USB · \(payload.count) bytes"
        } else if isNetworkPeerConnected {
            send(bytes, to: networkDestination)
            lastEvent = "Logic MCU → Network · \(payload.count) bytes"
        }
    }

    private var hasNetworkEndpoints: Bool {
        connectedNetworkSource != 0
            && networkDestination != 0
    }

    private var isNetworkPeerConnected: Bool {
        guard hasNetworkEndpoints, let lastNetworkPeerSeen else { return false }
        return Date().timeIntervalSince(lastNetworkPeerSeen) < 3
    }

    private func reconnectNetworkEndpoints() {
        let pair = networkEndpointPair()
        let source = pair?.source ?? 0
        if connectedNetworkSource != 0, connectedNetworkSource != source {
            MIDIPortDisconnectSource(networkInputPort, connectedNetworkSource)
            connectedNetworkSource = 0
            lastNetworkPeerSeen = nil
        }
        if source != 0, connectedNetworkSource == 0,
           MIDIPortConnectSource(networkInputPort, source, nil) == noErr {
            connectedNetworkSource = source
        }
        if networkDestination != pair?.destination {
            lastNetworkPeerSeen = nil
        }
        networkDestination = pair?.destination ?? 0
        refreshNetworkStatus()
    }

    private func networkEndpointPair() -> (source: MIDIEndpointRef, destination: MIDIEndpointRef)? {
        for sourceIndex in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(sourceIndex)
            let name = Self.endpointName(source)
            guard source != 0,
                  name.localizedCaseInsensitiveContains("RTP") else { continue }

            for destinationIndex in 0..<MIDIGetNumberOfDestinations() {
                let destination = MIDIGetDestination(destinationIndex)
                if destination != 0, Self.endpointName(destination) == name {
                    return (source, destination)
                }
            }
        }
        return nil
    }

    private func refreshNetworkStatus() {
        if isNetworkPeerConnected {
            networkStatus = "Connected"
        } else if hasNetworkEndpoints {
            networkStatus = "Handshake"
        } else {
            networkStatus = "Waiting"
        }
    }

    private func refreshDiagnostics() {
        let sessionSource = networkSession.sourceEndpoint()
        let sessionDestination = networkSession.destinationEndpoint()
        networkSessionDiagnostics = [
            networkSession.isEnabled ? "enabled" : "disabled",
            "source #\(sessionSource)",
            "destination #\(sessionDestination)",
            "connections \(networkSession.connections().count)",
            "contacts \(networkSession.contacts().count)"
        ].joined(separator: " · ")

        let sources = (0..<MIDIGetNumberOfSources()).map {
            Self.endpointDescription(MIDIGetSource($0), kind: "Source")
        }
        let destinations = (0..<MIDIGetNumberOfDestinations()).map {
            Self.endpointDescription(MIDIGetDestination($0), kind: "Destination")
        }
        endpointDiagnostics = sources + destinations
    }

    private func reconnectDiagnosticSources() {
        guard diagnosticInputPort != 0 else { return }
        let candidates = Set((0..<MIDIGetNumberOfSources()).compactMap { index -> MIDIEndpointRef? in
            let source = MIDIGetSource(index)
            guard source != 0,
                  source != mcuToLogic,
                  source != connectedUSBSource,
                  !Self.endpointName(source).localizedCaseInsensitiveContains("iPad Controller") else {
                return nil
            }
            return source
        })

        for source in connectedDiagnosticSources.subtracting(candidates) {
            MIDIPortDisconnectSource(diagnosticInputPort, source)
            connectedDiagnosticSources.remove(source)
        }

        for source in candidates.subtracting(connectedDiagnosticSources) {
            let sourceRefCon = UnsafeMutableRawPointer(bitPattern: Int(source))
            if MIDIPortConnectSource(diagnosticInputPort, source, sourceRefCon) == noErr {
                connectedDiagnosticSources.insert(source)
            }
        }
    }

    private func observeDiagnosticInput(_ bytes: [UInt8], source: MIDIEndpointRef) {
        guard source != 0, !bytes.isEmpty else { return }
        let preview = bytes.prefix(12).map { String(format: "%02X", $0) }.joined(separator: " ")
        lastObservedInput = "\(Self.endpointName(source)) · #\(source) · \(bytes.count) bytes · \(preview)"
    }

    private func sendHandshakes() {
        guard let frame = BridgeFrameCodec.encode(
            lane: .control,
            payload: BridgeProtocolConstants.handshakePayload
        ) else { return }
        if isUSBConnected { send(frame, to: usbDestination) }
        if hasNetworkEndpoints { send(frame, to: networkDestination) }
        refreshNetworkStatus()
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
        stringProperty(endpoint, property: kMIDIPropertyDisplayName)
    }

    nonisolated private static func endpointDescription(
        _ endpoint: MIDIEndpointRef,
        kind: String
    ) -> String {
        guard endpoint != 0 else { return "\(kind) unavailable" }
        var uniqueID: Int32 = 0
        let hasUniqueID = MIDIObjectGetIntegerProperty(
            endpoint,
            kMIDIPropertyUniqueID,
            &uniqueID
        ) == noErr
        var entity = MIDIEntityRef()
        var device = MIDIDeviceRef()
        if MIDIEndpointGetEntity(endpoint, &entity) == noErr, entity != 0 {
            _ = MIDIEntityGetDevice(entity, &device)
        }

        let entityName = entity == 0 ? "—" : stringProperty(entity, property: kMIDIPropertyDisplayName)
        let deviceName = device == 0 ? "—" : stringProperty(device, property: kMIDIPropertyDisplayName)
        let id = hasUniqueID ? String(uniqueID) : "—"
        return "\(kind) #\(endpoint) · uid \(id) · \(endpointName(endpoint)) · entity \(entityName) · device \(deviceName)"
    }

    nonisolated private static func stringProperty(
        _ object: MIDIObjectRef,
        property: CFString
    ) -> String {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(object, property, &value) == noErr,
              let value else { return "" }
        return value.takeRetainedValue() as String
    }
}
