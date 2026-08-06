import Combine
import Foundation
import Network

@MainActor
final class OSCManager: ObservableObject {
    static let volumePath = "/lpic/mixer/1/volume"
    static let touchPath = "/lpic/mixer/1/volume/touch"
    static let labelPath = "/lpic/mixer/1/volume/label"
    static let valueStringPath = "/lpic/mixer/1/volume/valueString"

    @Published private(set) var isEnabled = false
    @Published private(set) var isReady = false
    @Published private(set) var lastError = "—"
    @Published private(set) var lastSent = "—"
    @Published private(set) var lastReceived = "—"
    @Published private(set) var volumeValue: Int?
    @Published private(set) var label = "Selected Track"
    @Published private(set) var valueString = "—"

    @Published var host: String
    @Published var logicPort: Int
    @Published var feedbackPort: Int

    private let defaults: UserDefaults
    private let queue = DispatchQueue(label: "LogicProiPadController.OSC")
    private var listener: NWListener?
    private var sender: NWConnection?
    private var isListenerReady = false
    private var isSenderReady = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        host = defaults.string(forKey: "osc.host") ?? ""
        logicPort = defaults.object(forKey: "osc.logicPort") as? Int ?? 9_000
        feedbackPort = defaults.object(forKey: "osc.feedbackPort") as? Int ?? 9_001
    }

    func setEnabled(_ enabled: Bool) {
        enabled ? start() : stop()
    }

    func applySettings(host: String, logicPort: Int, feedbackPort: Int) {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.host = trimmedHost
        self.logicPort = min(max(logicPort, 1), 65_535)
        self.feedbackPort = min(max(feedbackPort, 1), 65_535)
        defaults.set(self.host, forKey: "osc.host")
        defaults.set(self.logicPort, forKey: "osc.logicPort")
        defaults.set(self.feedbackPort, forKey: "osc.feedbackPort")
        if isEnabled {
            stop()
            start()
        }
    }

    func sendVolumeDelta(_ delta: Int) {
        for value in OSCProtocol.relativeFloats(for: delta) {
            send(path: Self.volumePath, arguments: [.float(value)])
        }
    }

    func sendTouch(_ isTouched: Bool) {
        send(path: Self.touchPath, arguments: [.float(isTouched ? 1 : 0)])
    }

    private func start() {
        guard !isEnabled else { return }
        isEnabled = true
        lastError = "—"

        guard !host.isEmpty else {
            lastError = "Enter the Mac host or IPv4 address"
            isReady = false
            return
        }

        guard let sendPort = NWEndpoint.Port(rawValue: UInt16(logicPort)),
              let receivePort = NWEndpoint.Port(rawValue: UInt16(feedbackPort)) else {
            lastError = "Invalid UDP port"
            isReady = false
            return
        }

        let sender = NWConnection(host: NWEndpoint.Host(host), port: sendPort, using: .udp)
        self.sender = sender
        sender.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    self.isSenderReady = true
                    self.updateReadyState()
                case let .failed(error):
                    self.isSenderReady = false
                    self.lastError = error.localizedDescription
                    self.isReady = false
                default:
                    break
                }
            }
        }
        sender.start(queue: queue)

        do {
            let listener = try NWListener(using: .udp, on: receivePort)
            self.listener = listener
            listener.service = NWListener.Service(name: "LogicPad", type: "_osc._udp")
            listener.serviceRegistrationUpdateHandler = { [weak self] update in
                Task { @MainActor in
                    guard let self else { return }
                    switch update {
                    case let .add(endpoint):
                        self.lastReceived = "Bonjour: \(endpoint)"
                    case .remove:
                        break
                    @unknown default:
                        break
                    }
                }
            }
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isListenerReady = true
                        self.updateReadyState()
                    case let .failed(error):
                        self.isListenerReady = false
                        self.lastError = error.localizedDescription
                        self.isReady = false
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                connection.start(queue: self.queue)
                self.receive(on: connection)
            }
            listener.start(queue: queue)
        } catch {
            lastError = error.localizedDescription
            isReady = false
        }
    }

    private func stop() {
        listener?.cancel()
        sender?.cancel()
        listener = nil
        sender = nil
        isListenerReady = false
        isSenderReady = false
        isEnabled = false
        isReady = false
    }

    nonisolated private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            if let data, !data.isEmpty {
                let messages = OSCProtocol.decode(data)
                Task { @MainActor in self?.consume(messages) }
            }
            if let error {
                Task { @MainActor in self?.lastError = error.localizedDescription }
                return
            }
            self?.receive(on: connection)
        }
    }

    private func send(path: String, arguments: [OSCArgument]) {
        guard isEnabled,
              let sender,
              let data = OSCProtocol.encode(OSCMessage(address: path, arguments: arguments)) else { return }
        sender.send(content: data, completion: .contentProcessed { [weak self] error in
            Task { @MainActor in
                if let error {
                    self?.lastError = error.localizedDescription
                } else {
                    self?.lastSent = path
                }
            }
        })
    }

    private func consume(_ messages: [OSCMessage]) {
        for message in messages {
            lastReceived = message.address
            switch message.address {
            case Self.volumePath:
                if let normalized = numericValue(message.arguments.first) {
                    volumeValue = min(max(Int((normalized * 127).rounded()), 0), 127)
                }
            case Self.labelPath:
                if case let .string(value)? = message.arguments.first { label = value }
            case Self.valueStringPath:
                if case let .string(value)? = message.arguments.first { valueString = value }
            default:
                break
            }
        }
    }

    private func numericValue(_ argument: OSCArgument?) -> Double? {
        switch argument {
        case let .float(value): Double(value)
        case let .int(value): Double(value)
        default: nil
        }
    }

    private func updateReadyState() {
        isReady = isEnabled && isListenerReady && isSenderReady
    }
}
