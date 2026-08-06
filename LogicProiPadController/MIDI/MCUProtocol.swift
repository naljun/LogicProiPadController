import Foundation

enum MCUMessage: Equatable {
    case fader(slot: Int, value: Int)
    case pan(slot: Int, position: Int)
    case lcd(offset: Int, bytes: [UInt8])
    case button(slot: Int, button: MCUChannelButton, isOn: Bool)
}

struct MCUProtocol {
    static let faderRange = 0...16_383
    static let lcdPrefix: [UInt8] = [0xF0, 0x00, 0x00, 0x66, 0x14, 0x12]

    static func fader(slot: Int, value: Int) -> [UInt8]? {
        guard (0..<8).contains(slot), faderRange.contains(value) else { return nil }
        return [
            0xE0 | UInt8(slot),
            UInt8(value & 0x7F),
            UInt8((value >> 7) & 0x7F)
        ]
    }

    static func touch(slot: Int, isTouched: Bool) -> [UInt8]? {
        guard (0..<8).contains(slot) else { return nil }
        return [0x90, 0x68 + UInt8(slot), isTouched ? 0x7F : 0x00]
    }

    static func select(slot: Int, isPressed: Bool) -> [UInt8]? {
        guard (0..<8).contains(slot) else { return nil }
        return [0x90, 0x18 + UInt8(slot), isPressed ? 0x7F : 0x00]
    }

    static func button(slot: Int, button: MCUChannelButton, isPressed: Bool) -> [UInt8]? {
        guard (0..<8).contains(slot) else { return nil }
        let baseNote: UInt8 = button == .solo ? 0x08 : 0x10
        return [0x90, baseNote + UInt8(slot), isPressed ? 0x7F : 0x00]
    }

    static func vPot(slot: Int, delta: Int) -> [[UInt8]] {
        guard (0..<8).contains(slot), delta != 0 else { return [] }

        var remaining = abs(delta)
        var messages: [[UInt8]] = []
        while remaining > 0 {
            let step = min(remaining, 0x3F)
            let value = UInt8(step) | (delta < 0 ? 0x40 : 0x00)
            messages.append([0xB0, 0x10 + UInt8(slot), value])
            remaining -= step
        }
        return messages
    }

    static func pan(slot: Int, delta: Int) -> [[UInt8]] {
        vPot(slot: slot, delta: delta)
    }

    static func vPotPush(slot: Int, isPressed: Bool) -> [UInt8]? {
        guard (0..<8).contains(slot) else { return nil }
        return [0x90, 0x20 + UInt8(slot), isPressed ? 0x7F : 0x00]
    }

    static func globalButton(_ button: MCUGlobalButton, isPressed: Bool) -> [UInt8] {
        [0x90, button.note, isPressed ? 0x7F : 0x00]
    }

    static func bank(direction: MCUBankDirection, isPressed: Bool) -> [UInt8] {
        [0x90, direction.note, isPressed ? 0x7F : 0x00]
    }

    static func adjustedFaderValue(currentValue: Int, delta: Int) -> Int {
        min(max(currentValue + delta, faderRange.lowerBound), faderRange.upperBound)
    }
}

enum MCUGlobalButton: Equatable {
    case track
    case pan
    case plugin
    case nameValue
    case channelLeft
    case channelRight
    case cursorUp
    case cursorDown
    case cursorLeft
    case cursorRight

    var note: UInt8 {
        switch self {
        case .track: 0x28
        case .pan: 0x2A
        case .plugin: 0x2B
        case .nameValue: 0x34
        case .channelLeft: 0x30
        case .channelRight: 0x31
        case .cursorUp: 0x60
        case .cursorDown: 0x61
        case .cursorLeft: 0x62
        case .cursorRight: 0x63
        }
    }
}

enum MCUTrackDirection: Equatable { case previous, next }
enum MCUParameterDirection: Equatable { case previous, next }
enum MCUInsertDirection: Equatable { case previous, next }

enum MCUPluginTransition {
    static let insertSelection: [MCUGlobalButton] = [.track, .plugin, .plugin]
    static let restorePan: [MCUGlobalButton] = [.pan]

    static func track(_ direction: MCUTrackDirection) -> [MCUGlobalButton] {
        [
            .track,
            direction == .previous ? .channelLeft : .channelRight,
            .plugin,
            .plugin
        ]
    }
}

enum MCUBankDirection: Equatable {
    case left
    case right

    var note: UInt8 {
        switch self {
        case .left: 0x2E
        case .right: 0x2F
        }
    }
}

struct MCUMessageParser {
    private var runningStatus: UInt8?
    private var dataBytes: [UInt8] = []
    private var systemExclusiveBytes: [UInt8]?

    mutating func consume(_ bytes: [UInt8]) -> [MCUMessage] {
        var messages: [MCUMessage] = []

        for byte in bytes {
            if systemExclusiveBytes != nil {
                systemExclusiveBytes?.append(byte)
                if byte == 0xF7 {
                    if let message = Self.decodeSystemExclusive(systemExclusiveBytes ?? []) {
                        messages.append(message)
                    }
                    systemExclusiveBytes = nil
                }
                continue
            }

            if byte == 0xF0 {
                systemExclusiveBytes = [byte]
                runningStatus = nil
                dataBytes.removeAll(keepingCapacity: true)
                continue
            }

            if byte >= 0xF8 {
                continue
            }

            if byte & 0x80 != 0 {
                runningStatus = byte < 0xF0 ? byte : nil
                dataBytes.removeAll(keepingCapacity: true)
                continue
            }

            guard let runningStatus else { continue }
            dataBytes.append(byte)

            let messageType = runningStatus & 0xF0
            let requiredCount = (messageType == 0xC0 || messageType == 0xD0) ? 1 : 2
            guard dataBytes.count == requiredCount else { continue }

            if messageType == 0xE0 {
                let slot = Int(runningStatus & 0x0F)
                if slot < 8 {
                    let value = Int(dataBytes[0]) | (Int(dataBytes[1]) << 7)
                    messages.append(.fader(slot: slot, value: value))
                }
            } else if messageType == 0xB0,
                      (0x30...0x37).contains(dataBytes[0]) {
                let slot = Int(dataBytes[0] - 0x30)
                messages.append(.pan(slot: slot, position: Int(dataBytes[1] & 0x0F)))
            } else if messageType == 0x90 || messageType == 0x80 {
                let note = dataBytes[0]
                let isOn = messageType == 0x90 && dataBytes[1] != 0
                if (0x08...0x0F).contains(note) {
                    messages.append(.button(slot: Int(note - 0x08), button: .solo, isOn: isOn))
                } else if (0x10...0x17).contains(note) {
                    messages.append(.button(slot: Int(note - 0x10), button: .mute, isOn: isOn))
                }
            }
            dataBytes.removeAll(keepingCapacity: true)
        }

        return messages
    }

    private static func decodeSystemExclusive(_ bytes: [UInt8]) -> MCUMessage? {
        guard bytes.count >= 8,
              Array(bytes.prefix(MCUProtocol.lcdPrefix.count)) == MCUProtocol.lcdPrefix,
              bytes.last == 0xF7 else { return nil }

        let offset = Int(bytes[MCUProtocol.lcdPrefix.count])
        guard offset < 112 else { return nil }
        let content = Array(bytes.dropFirst(MCUProtocol.lcdPrefix.count + 1).dropLast())
        return .lcd(offset: offset, bytes: content)
    }
}
