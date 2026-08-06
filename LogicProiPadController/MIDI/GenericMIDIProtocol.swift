import Foundation

enum MIDISignal: Hashable, Codable {
    case controlChange(controller: UInt8)
    case pitchBend
}

struct MIDIMessageAddress: Hashable, Codable {
    let channel: UInt8
    let signal: MIDISignal

    init?(channel: Int, signal: MIDISignal) {
        guard (1...16).contains(channel) else { return nil }
        self.channel = UInt8(channel)
        self.signal = signal
    }
}

enum GenericMIDIProtocol {
    static let pitchBendCenter = 8_192

    static func relativeMessages(address: MIDIMessageAddress, delta: Int) -> [[UInt8]] {
        guard delta != 0 else { return [] }
        let channelNibble = address.channel - 1

        switch address.signal {
        case let .controlChange(controller):
            return RelativeMIDIEncoder.values(for: delta).map {
                [0xB0 | channelNibble, controller, $0]
            }
        case .pitchBend:
            var remaining = delta
            var messages: [[UInt8]] = []
            while remaining != 0 {
                let step = min(max(remaining, -8_192), 8_191)
                messages.append(pitchBend(channelNibble: channelNibble, value: pitchBendCenter + step))
                messages.append(pitchBend(channelNibble: channelNibble, value: pitchBendCenter))
                remaining -= step
            }
            return messages
        }
    }

    static func absoluteCCMessage(address: MIDIMessageAddress, value: Int) -> [UInt8]? {
        guard case let .controlChange(controller) = address.signal else { return nil }
        return [
            0xB0 | (address.channel - 1),
            controller,
            UInt8(clamping: min(max(value, 0), 127))
        ]
    }

    static func noteMessage(
        channel: Int,
        note: Int,
        velocity: Int,
        isOn: Bool
    ) -> [UInt8]? {
        guard (1...16).contains(channel), (0...127).contains(note) else { return nil }
        return [
            (isOn ? 0x90 : 0x80) | UInt8(channel - 1),
            UInt8(note),
            UInt8(clamping: min(max(velocity, 0), 127))
        ]
    }

    private static func pitchBend(channelNibble: UInt8, value: Int) -> [UInt8] {
        [
            0xE0 | channelNibble,
            UInt8(value & 0x7F),
            UInt8((value >> 7) & 0x7F)
        ]
    }
}

struct MIDINoteEvent: Equatable {
    let channel: Int
    let note: Int
    let velocity: Int
}

struct MIDINoteParser {
    private var runningStatus: UInt8?
    private var dataBytes: [UInt8] = []
    private var isInsideSystemExclusive = false

    mutating func consume(_ bytes: [UInt8]) -> [MIDINoteEvent] {
        var events: [MIDINoteEvent] = []
        for byte in bytes {
            if isInsideSystemExclusive {
                if byte == 0xF7 { isInsideSystemExclusive = false }
                continue
            }
            if byte == 0xF0 {
                isInsideSystemExclusive = true
                runningStatus = nil
                dataBytes.removeAll(keepingCapacity: true)
                continue
            }
            if byte >= 0xF8 { continue }
            if byte & 0x80 != 0 {
                runningStatus = byte < 0xF0 ? byte : nil
                dataBytes.removeAll(keepingCapacity: true)
                continue
            }

            guard let runningStatus else { continue }
            dataBytes.append(byte)
            let type = runningStatus & 0xF0
            let requiredCount = (type == 0xC0 || type == 0xD0) ? 1 : 2
            guard dataBytes.count == requiredCount else { continue }
            if type == 0x90, dataBytes[1] > 0 {
                events.append(MIDINoteEvent(
                    channel: Int(runningStatus & 0x0F) + 1,
                    note: Int(dataBytes[0]),
                    velocity: Int(dataBytes[1])
                ))
            }
            dataBytes.removeAll(keepingCapacity: true)
        }
        return events
    }
}

struct GenericMIDIFeedback: Equatable {
    let address: MIDIMessageAddress
    let value: Int
}

struct GenericMIDIParser {
    private var runningStatus: UInt8?
    private var dataBytes: [UInt8] = []
    private var isInsideSystemExclusive = false

    mutating func consume(_ bytes: [UInt8]) -> [GenericMIDIFeedback] {
        var feedback: [GenericMIDIFeedback] = []

        for byte in bytes {
            if isInsideSystemExclusive {
                if byte == 0xF7 { isInsideSystemExclusive = false }
                continue
            }
            if byte == 0xF0 {
                isInsideSystemExclusive = true
                runningStatus = nil
                dataBytes.removeAll(keepingCapacity: true)
                continue
            }
            if byte >= 0xF8 { continue }
            if byte & 0x80 != 0 {
                runningStatus = byte < 0xF0 ? byte : nil
                dataBytes.removeAll(keepingCapacity: true)
                continue
            }

            guard let runningStatus else { continue }
            dataBytes.append(byte)
            let type = runningStatus & 0xF0
            let requiredCount = (type == 0xC0 || type == 0xD0) ? 1 : 2
            guard dataBytes.count == requiredCount else { continue }

            let channel = Int(runningStatus & 0x0F) + 1
            if type == 0xB0,
               let address = MIDIMessageAddress(
                channel: channel,
                signal: .controlChange(controller: dataBytes[0])
               ) {
                feedback.append(GenericMIDIFeedback(address: address, value: Int(dataBytes[1])))
            } else if type == 0xE0,
                      let address = MIDIMessageAddress(channel: channel, signal: .pitchBend) {
                let rawValue = Int(dataBytes[0]) | (Int(dataBytes[1]) << 7)
                let normalized = Int((Double(rawValue) / 16_383.0 * 127.0).rounded())
                feedback.append(GenericMIDIFeedback(address: address, value: normalized))
            }
            dataBytes.removeAll(keepingCapacity: true)
        }

        return feedback
    }
}
