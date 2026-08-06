@preconcurrency import CoreMIDI
import Combine
import Foundation

struct MIDIDestination: Identifiable, Hashable {
    let id: MIDIEndpointRef
    let name: String
}

struct MIDIPacketListDecoder {
    static func bytes(from packetList: UnsafePointer<MIDIPacketList>) -> [UInt8] {
        guard let packetOffset = MemoryLayout<MIDIPacketList>.offset(of: \.packet) else {
            return []
        }

        var packetPointer = UnsafeRawPointer(packetList)
            .advanced(by: packetOffset)
            .assumingMemoryBound(to: MIDIPacket.self)
        var receivedBytes: [UInt8] = []

        for _ in 0..<packetList.pointee.numPackets {
            let packet = packetPointer.pointee
            let bytes = withUnsafeBytes(of: packet.data) {
                Array($0.prefix(Int(packet.length)))
            }
            receivedBytes.append(contentsOf: bytes)
            packetPointer = UnsafePointer(MIDIPacketNext(UnsafeMutablePointer(mutating: packetPointer)))
        }

        return receivedBytes
    }
}

@MainActor
final class MIDIManager: ObservableObject {
    @Published private(set) var destinations: [MIDIDestination] = []
    @Published var selectedDestinationID: MIDIEndpointRef? {
        didSet { updateMIDIInputConnection() }
    }
    @Published private(set) var isNetworkSessionEnabled = false
    @Published private(set) var networkConnectionCount = 0
    @Published private(set) var isMCUInputConnected = false
    @Published private(set) var mcuState = MCUControllerState()
    @Published private(set) var pluginControllerState = MCUPluginControllerState()
    @Published private(set) var mcuDisplayContext = MCUDisplayContext.mixer
    @Published private(set) var isPluginTransitioning = false
    @Published private(set) var lastMCUReceived = "—"
    @Published private(set) var lastMCUSent = "—"
    @Published private(set) var lastTransportSend = "—"
    @Published private(set) var genericFeedbackValues: [MIDIMessageAddress: Int] = [:]
    @Published private(set) var learnedNoteEvent: MIDINoteEvent?
    @Published private(set) var isNoteLearnArmed = false

    private var client = MIDIClientRef()
    private var outputPort = MIDIPortRef()
    private var inputPort = MIDIPortRef()
    private var connectedInputSource = MIDIEndpointRef()
    private let networkSession = MIDINetworkSession.default()
    private var networkSessionCancellable: AnyCancellable?
    private var mcuParser = MCUMessageParser()
    private var genericMIDIParser = GenericMIDIParser()
    private var noteParser = MIDINoteParser()
    private var bridgeFrameDecoder = BridgeFrameStreamDecoder()
    private var networkBridgeLastSeen: Date?
    private var touchedMCUSlots: Set<Int> = []
    private var pluginTransitionTask: Task<Void, Never>?
    private var isMIDIActive = true

    var selectedDestination: MIDIDestination? {
        destinations.first { $0.id == selectedDestinationID }
    }

    var isMCUReady: Bool {
        guard selectedDestinationID != nil, isMCUInputConnected else { return false }
        if selectedDestinationID == networkSession.destinationEndpoint() {
            return networkSession.isEnabled && networkConnectionCount > 0
        }
        return true
    }

    var connectionDescription: String {
        guard let selectedDestination else { return "Select MIDI Output" }
        if selectedDestination.id == networkSession.destinationEndpoint() {
            guard networkConnectionCount > 0 else { return "Waiting for Mac" }
            return isMCUReady ? "Network MIDI Bidirectional" : "Waiting for Network MIDI input"
        }
        return isMCUReady ? "USB MIDI Bidirectional" : "Waiting for USB MIDI input"
    }

    init() {
        MIDIClientCreateWithBlock("LogicProiPadController" as CFString, &client) {
            [weak self] _ in
            Task { @MainActor in
                self?.refreshDestinations()
            }
        }
        MIDIOutputPortCreate(client, "Relative Fader Output" as CFString, &outputPort)
        MIDIInputPortCreateWithBlock(client, "MCU Input" as CFString, &inputPort) {
            [weak self] packetList, _ in
            let receivedBytes = MIDIPacketListDecoder.bytes(from: packetList)

            guard !receivedBytes.isEmpty else { return }
            Task { @MainActor in
                self?.receiveMCUBytes(receivedBytes)
            }
        }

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
        if inputPort != 0 {
            MIDIPortDispose(inputPort)
        }
        if outputPort != 0 {
            MIDIPortDispose(outputPort)
        }
        if client != 0 {
            MIDIClientDispose(client)
        }
    }

    func setNetworkSessionEnabled(_ isEnabled: Bool) {
        isMIDIActive = isEnabled
        if !isEnabled {
            pluginTransitionTask?.cancel()
            pluginTransitionTask = nil
            isPluginTransitioning = false
            endMCUTouch()
            mcuState.resetForBankChange()
            pluginControllerState.reset()
            mcuDisplayContext = .mixer
            mcuParser = MCUMessageParser()
            genericMIDIParser = GenericMIDIParser()
            noteParser = MIDINoteParser()
            cancelNoteLearn()
            bridgeFrameDecoder = BridgeFrameStreamDecoder()
            networkBridgeLastSeen = nil
            genericFeedbackValues.removeAll()
        }
        networkSession.connectionPolicy = .anyone
        networkSession.isEnabled = isEnabled
        updateMIDIInputConnection()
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

        let idamDestination = destinations.first {
            $0.name.localizedCaseInsensitiveContains("IDAM")
        }
        let previousWasNetwork = previousSelection == networkSession.destinationEndpoint()

        if (previousSelection == nil || previousWasNetwork), let idamDestination {
            selectedDestinationID = idamDestination.id
        } else if let previousSelection,
                  destinations.contains(where: { $0.id == previousSelection }) {
            selectedDestinationID = previousSelection
        } else if networkSession.isEnabled,
                  destinations.contains(where: { $0.id == networkSession.destinationEndpoint() }) {
            selectedDestinationID = networkSession.destinationEndpoint()
        } else {
            selectedDestinationID = destinations.first?.id
        }
        updateMIDIInputConnection()
    }

    func sendRelativeCC(controller: UInt8, delta: Int) {
        guard let address = MIDIMessageAddress(
            channel: 1,
            signal: .controlChange(controller: controller)
        ) else { return }
        sendRelativeMIDI(address: address, delta: delta)
    }

    func sendRelativeMIDI(address: MIDIMessageAddress, delta: Int) {
        guard let destination = selectedDestinationID, delta != 0 else { return }
        guard destination != networkSession.destinationEndpoint() || networkSession.isEnabled else { return }
        for bytes in GenericMIDIProtocol.relativeMessages(address: address, delta: delta) {
            send(bytes: bytes, lane: .instrument, to: destination)
        }
    }

    func sendAbsoluteCC(address: MIDIMessageAddress, value: Int) {
        guard let destination = selectedDestinationID,
              destination != networkSession.destinationEndpoint() || networkSession.isEnabled,
              let bytes = GenericMIDIProtocol.absoluteCCMessage(address: address, value: value) else { return }
        send(bytes: bytes, lane: .instrument, to: destination)
    }

    func sendNote(channel: Int, note: Int, velocity: Int, isOn: Bool) {
        guard let destination = selectedDestinationID,
              destination != networkSession.destinationEndpoint() || networkSession.isEnabled,
              let bytes = GenericMIDIProtocol.noteMessage(
                channel: channel,
                note: note,
                velocity: velocity,
                isOn: isOn
              ) else { return }
        send(bytes: bytes, lane: .instrument, to: destination)
    }

    func armNoteLearn() {
        learnedNoteEvent = nil
        isNoteLearnArmed = true
    }

    func cancelNoteLearn() {
        isNoteLearnArmed = false
    }

    func beginMCUTouch(slots: Set<Int>) {
        guard isMCUReady else { return }
        endMCUTouch()

        for slot in slots.sorted() where mcuState.channels.indices.contains(slot) && mcuState.channels[slot].hasFeedback {
            guard let bytes = MCUProtocol.touch(slot: slot, isTouched: true) else { continue }
            touchedMCUSlots.insert(slot)
            sendMCU(bytes, diagnostic: "Touch ON · CH \(slot + 1)")
        }
    }

    func selectMCUChannel(slot: Int) {
        guard isMCUReady,
              let press = MCUProtocol.select(slot: slot, isPressed: true),
              let release = MCUProtocol.select(slot: slot, isPressed: false) else { return }

        endMCUTouch()
        sendMCU(press, diagnostic: "Select · CH \(slot + 1)")
        sendMCU(release, diagnostic: "Select · CH \(slot + 1)")
    }

    func adjustMCUFader(slot: Int, delta: Int) {
        guard isMCUReady,
              delta != 0,
              mcuState.channels.indices.contains(slot),
              let currentValue = mcuState.channels[slot].faderValue else { return }

        let newValue = MCUProtocol.adjustedFaderValue(
            currentValue: currentValue,
            delta: delta
        )
        guard newValue != currentValue,
              let bytes = MCUProtocol.fader(slot: slot, value: newValue) else { return }

        mcuState.setFaderValue(newValue, slot: slot)
        sendMCU(bytes, diagnostic: "Fader \(slot + 1) · \(newValue)")
    }

    func adjustMCUFaders(slots: Set<Int>, delta: Int) {
        for slot in slots.sorted() {
            adjustMCUFader(slot: slot, delta: delta)
        }
    }

    func adjustMCUPans(slots: Set<Int>, delta: Int) {
        guard isMCUReady, delta != 0 else { return }
        for slot in slots.sorted() where mcuState.channels.indices.contains(slot) && mcuState.channels[slot].hasPanFeedback {
            for bytes in MCUProtocol.pan(slot: slot, delta: delta) {
                sendMCU(bytes, diagnostic: "Pan \(slot + 1) · \(delta)")
            }
        }
    }

    func toggleMCUButton(_ button: MCUChannelButton, slots: Set<Int>) {
        guard isMCUReady else { return }
        for slot in slots.sorted() {
            guard let press = MCUProtocol.button(slot: slot, button: button, isPressed: true),
                  let release = MCUProtocol.button(slot: slot, button: button, isPressed: false) else { continue }
            let name = button == .solo ? "Solo" : "Mute"
            sendMCU(press, diagnostic: "\(name) · CH \(slot + 1)")
            sendMCU(release, diagnostic: "\(name) · CH \(slot + 1)")
        }
    }

    func enterMCUPluginInsertSelection() {
        guard isMCUReady else { return }
        mcuDisplayContext = .pluginController
        pluginControllerState.reset()
        runPluginTransition(MCUPluginTransition.insertSelection, diagnostic: "Plugin Inserts")
    }

    func restoreMCUMixerPan() {
        pluginTransitionTask?.cancel()
        pluginTransitionTask = nil
        isPluginTransitioning = false
        mcuDisplayContext = .mixer
        pluginControllerState.reset()
        mcuState.prepareForPanFeedback()
        guard isMCUReady else { return }
        sendGlobalMCUButton(.pan, diagnostic: "Restore Pan")
    }

    func changeMCUPluginTrack(_ direction: MCUTrackDirection) {
        guard isMCUReady else { return }
        mcuDisplayContext = .pluginController
        pluginControllerState.reset()
        runPluginTransition(
            MCUPluginTransition.track(direction),
            diagnostic: direction == .previous ? "Previous Track Inserts" : "Next Track Inserts"
        )
    }

    func selectMCUPluginInsert(slot: Int) {
        guard isMCUReady,
              let press = MCUProtocol.vPotPush(slot: slot, isPressed: true),
              let release = MCUProtocol.vPotPush(slot: slot, isPressed: false) else { return }
        pluginControllerState.reset()
        sendMCU(press, diagnostic: "Edit Insert \(slot + 1)")
        sendMCU(release, diagnostic: "Edit Insert \(slot + 1)")
    }

    func adjustMCUPluginParameter(slot: Int, delta: Int) {
        guard isMCUReady, mcuDisplayContext == .pluginController, delta != 0 else { return }
        for bytes in MCUProtocol.vPot(slot: slot, delta: delta) {
            sendMCU(bytes, diagnostic: "Parameter \(slot + 1) · \(delta)")
        }
    }

    func pushMCUPluginParameter(slot: Int) {
        guard isMCUReady,
              mcuDisplayContext == .pluginController,
              let press = MCUProtocol.vPotPush(slot: slot, isPressed: true),
              let release = MCUProtocol.vPotPush(slot: slot, isPressed: false) else { return }
        sendMCU(press, diagnostic: "Parameter \(slot + 1) Push")
        sendMCU(release, diagnostic: "Parameter \(slot + 1) Push")
    }

    func changeMCUPluginPage(_ direction: MCUParameterDirection) {
        pluginControllerState.reset()
        sendGlobalMCUButton(
            direction == .previous ? .cursorLeft : .cursorRight,
            diagnostic: direction == .previous ? "Previous Parameter Page" : "Next Parameter Page"
        )
    }

    func changeMCUPluginInsert(_ direction: MCUInsertDirection) {
        pluginControllerState.reset()
        sendGlobalMCUButton(
            direction == .previous ? .cursorUp : .cursorDown,
            diagnostic: direction == .previous ? "Previous Insert" : "Next Insert"
        )
    }

    func toggleMCUNameValue() {
        pluginControllerState.reset()
        sendGlobalMCUButton(.nameValue, diagnostic: "Name / Value")
    }

    func endMCUTouch() {
        let slots = touchedMCUSlots
        touchedMCUSlots.removeAll()
        for slot in slots.sorted() {
            guard let bytes = MCUProtocol.touch(slot: slot, isTouched: false) else { continue }
            sendMCU(bytes, diagnostic: "Touch OFF · CH \(slot + 1)")
        }
    }

    func changeMCUBank(_ direction: MCUBankDirection) {
        guard isMCUReady else { return }
        endMCUTouch()
        sendMCU(
            MCUProtocol.bank(direction: direction, isPressed: true),
            diagnostic: direction == .left ? "Bank Left" : "Bank Right"
        )
        sendMCU(
            MCUProtocol.bank(direction: direction, isPressed: false),
            diagnostic: direction == .left ? "Bank Left" : "Bank Right"
        )
        mcuState.resetForBankChange()
    }

    private func refreshNetworkState() {
        isNetworkSessionEnabled = networkSession.isEnabled
        networkConnectionCount = networkSession.connections().count
        if networkConnectionCount == 0 {
            genericFeedbackValues.removeAll()
        }
        updateMIDIInputConnection()
        refreshDestinations()
    }

    private func updateMIDIInputConnection() {
        guard inputPort != 0 else { return }
        let source = matchingInputSource()

        if connectedInputSource != 0, (!isMIDIActive || connectedInputSource != source) {
            MIDIPortDisconnectSource(inputPort, connectedInputSource)
            connectedInputSource = 0
        }

        if isMIDIActive, source != 0, connectedInputSource == 0 {
            let status = MIDIPortConnectSource(inputPort, source, nil)
            if status == noErr {
                connectedInputSource = source
            }
        }
        isMCUInputConnected = connectedInputSource != 0
    }

    private func matchingInputSource() -> MIDIEndpointRef {
        guard let selectedDestination else { return 0 }
        if selectedDestination.id == networkSession.destinationEndpoint() {
            return networkSession.isEnabled ? networkSession.sourceEndpoint() : 0
        }

        for index in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(index)
            if source != 0, Self.endpointName(source) == selectedDestination.name {
                return source
            }
        }
        return 0
    }

    private func receiveMCUBytes(_ bytes: [UInt8]) {
        if isUSBBridgeSelected {
            consumeBridgeFrames(bridgeFrameDecoder.consume(bytes))
            return
        }
        if selectedDestinationID == networkSession.destinationEndpoint() {
            let wasCollecting = bridgeFrameDecoder.isCollectingFrame
            let isFrameStart = BridgeFrameCodec.hasFramePrefix(bytes)
            let frames = bridgeFrameDecoder.consume(bytes)
            if wasCollecting || isFrameStart || !frames.isEmpty {
                consumeBridgeFrames(frames)
                return
            }
        }
        consumeMCUPayload(bytes)
    }

    private func consumeBridgeFrames(_ frames: [BridgeFrame]) {
        for frame in frames {
            switch frame.lane {
            case .control:
                if frame.payload == BridgeProtocolConstants.handshakePayload {
                    networkBridgeLastSeen = Date()
                    sendBridgeHandshakeAcknowledgement()
                }
            case .mcu:
                consumeMCUPayload(frame.payload)
            case .instrument:
                break
            }
        }
    }

    private func consumeMCUPayload(_ bytes: [UInt8]) {
        if isNoteLearnArmed, let event = noteParser.consume(bytes).first {
            learnedNoteEvent = event
            isNoteLearnArmed = false
        } else {
            _ = noteParser.consume(bytes)
        }
        for feedback in genericMIDIParser.consume(bytes) {
            genericFeedbackValues[feedback.address] = feedback.value
        }
        let messages = mcuParser.consume(bytes)
        for message in messages {
            switch MCUFeedbackRoute.route(for: message, context: mcuDisplayContext) {
            case .pluginController:
                pluginControllerState.apply(message)
            case .mixer:
                mcuState.apply(message)
            }
            switch message {
            case let .fader(slot, value):
                lastMCUReceived = "Fader \(slot + 1) · \(value)"
            case let .pan(slot, position):
                let label = mcuDisplayContext == .pluginController ? "Parameter" : "Pan"
                lastMCUReceived = "\(label) \(slot + 1) · \(position)"
            case let .lcd(offset, bytes):
                lastMCUReceived = "LCD \(offset) · \(bytes.count) bytes"
            case let .button(slot, button, isOn):
                let name = button == .solo ? "Solo" : "Mute"
                lastMCUReceived = "\(name) \(slot + 1) · \(isOn ? "On" : "Off")"
            }
        }
    }

    private func sendMCU(_ bytes: [UInt8], diagnostic: String) {
        guard let destination = selectedDestinationID,
              destination != networkSession.destinationEndpoint() || networkSession.isEnabled else { return }
        send(bytes: bytes, lane: .mcu, to: destination)
        lastMCUSent = diagnostic
    }

    private func sendGlobalMCUButton(_ button: MCUGlobalButton, diagnostic: String) {
        guard isMCUReady else { return }
        sendMCU(MCUProtocol.globalButton(button, isPressed: true), diagnostic: diagnostic)
        sendMCU(MCUProtocol.globalButton(button, isPressed: false), diagnostic: diagnostic)
    }

    private func runPluginTransition(_ buttons: [MCUGlobalButton], diagnostic: String) {
        pluginTransitionTask?.cancel()
        isPluginTransitioning = true
        pluginTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for button in buttons {
                guard !Task.isCancelled else { return }
                self.sendGlobalMCUButton(button, diagnostic: diagnostic)
                try? await Task.sleep(for: .milliseconds(35))
            }
            guard !Task.isCancelled else { return }
            self.isPluginTransitioning = false
            self.pluginTransitionTask = nil
        }
    }

    private func sendBridgeHandshakeAcknowledgement() {
        guard let destination = selectedDestinationID else { return }
        send(
            bytes: BridgeProtocolConstants.handshakeAcknowledgementPayload,
            lane: .control,
            to: destination
        )
    }

    private func sendCC(
        controller: UInt8,
        value: UInt8,
        to destination: MIDIEndpointRef
    ) {
        let bytes: [UInt8] = [0xB0, controller, value]
        send(bytes: bytes, lane: .instrument, to: destination)
    }

    private func send(bytes: [UInt8], lane: BridgeLane, to destination: MIDIEndpointRef) {
        let outputBytes: [UInt8]
        if isBridgeTransportSelected {
            guard let framed = BridgeFrameCodec.encode(lane: lane, payload: bytes) else { return }
            outputBytes = framed
        } else {
            outputBytes = bytes
        }

        var packetList = MIDIPacketList()
        let packet = MIDIPacketListInit(&packetList)

        outputBytes.withUnsafeBufferPointer { buffer in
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

        let status = MIDISend(outputPort, destination, &packetList)
        let laneName: String
        switch lane {
        case .control: laneName = "Control"
        case .mcu: laneName = "MCU"
        case .instrument: laneName = "Instrument"
        }
        lastTransportSend = "\(laneName) · \(outputBytes.count) bytes · status \(status)"
    }

    private var isUSBBridgeSelected: Bool {
        guard let selectedDestination else { return false }
        return selectedDestination.id != networkSession.destinationEndpoint()
            && selectedDestination.name.localizedCaseInsensitiveContains("IDAM")
    }

    private var isBridgeTransportSelected: Bool {
        if isUSBBridgeSelected { return true }
        guard selectedDestinationID == networkSession.destinationEndpoint(),
              let networkBridgeLastSeen else { return false }
        return Date().timeIntervalSince(networkBridgeLastSeen) < 3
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
