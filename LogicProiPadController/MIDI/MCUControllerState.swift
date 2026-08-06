import Foundation

enum MCUControlKind: Equatable {
    case pan
    case volume
}

enum MCUChannelButton: Equatable {
    case solo
    case mute
}

enum MCUDirectionalAction: Equatable {
    case solo
    case mute

    var button: MCUChannelButton {
        switch self {
        case .solo: .solo
        case .mute: .mute
        }
    }
}

enum MCUDirectionalGesture {
    static let threshold: CGFloat = 44

    static func action(for translation: CGSize) -> MCUDirectionalAction? {
        let horizontal = abs(translation.width)
        let vertical = abs(translation.height)
        guard vertical >= threshold, vertical > horizontal else { return nil }
        return translation.height < 0 ? .solo : .mute
    }
}

enum MCUPanGeometry {
    static func normalizedPosition(_ position: Int?) -> Double {
        guard let position else { return 0.5 }
        return min(max(Double(position - 1) / 10, 0), 1)
    }
}

enum MCUControlTarget: Hashable {
    case pan(slot: Int)
    case volume(slot: Int)

    var slot: Int {
        switch self {
        case let .pan(slot): slot
        case let .volume(slot): slot
        }
    }

    var kind: MCUControlKind {
        switch self {
        case .pan: .pan
        case .volume: .volume
        }
    }
}

struct MCUControlSelection: Equatable {
    private(set) var selectedTargets: Set<MCUControlTarget> = [.volume(slot: 0)]
    private(set) var heldTargets: Set<MCUControlTarget> = []

    mutating func beginPress(_ target: MCUControlTarget) -> Bool {
        if heldTargets.isEmpty {
            selectedTargets = [target]
        } else if heldTargets.allSatisfy({ $0.kind == target.kind }) {
            if selectedTargets.contains(target) {
                selectedTargets.remove(target)
            } else {
                selectedTargets.insert(target)
            }
        } else {
            return false
        }

        heldTargets.insert(target)
        return true
    }

    mutating func endPress(_ target: MCUControlTarget) {
        heldTargets.remove(target)
    }
}

struct MCUChannelState: Identifiable, Equatable {
    let slot: Int
    var faderValue: Int?
    var panPosition: Int?
    var trackName: String
    var displayText: String
    var isSoloed: Bool
    var isMuted: Bool

    var id: Int { slot }
    var hasFeedback: Bool { faderValue != nil }
    var hasPanFeedback: Bool { panPosition != nil }
    var normalizedFaderValue: Double {
        Double(faderValue ?? 0) / Double(MCUProtocol.faderRange.upperBound)
    }
}

struct MCUControllerState: Equatable {
    private(set) var channels: [MCUChannelState] = (0..<8).map {
        MCUChannelState(
            slot: $0,
            faderValue: nil,
            panPosition: nil,
            trackName: "",
            displayText: "",
            isSoloed: false,
            isMuted: false
        )
    }
    private var lcdBytes = Array(repeating: UInt8(ascii: " "), count: 112)

    mutating func apply(_ message: MCUMessage) {
        switch message {
        case let .fader(slot, value):
            guard channels.indices.contains(slot) else { return }
            channels[slot].faderValue = value
        case let .pan(slot, position):
            guard channels.indices.contains(slot) else { return }
            channels[slot].panPosition = position
        case let .lcd(offset, bytes):
            guard offset < lcdBytes.count else { return }
            for (index, byte) in bytes.enumerated() where offset + index < lcdBytes.count {
                lcdBytes[offset + index] = byte >= 0x20 && byte <= 0x7E ? byte : UInt8(ascii: " ")
            }
            refreshLCDText()
        case let .button(slot, button, isOn):
            guard channels.indices.contains(slot) else { return }
            switch button {
            case .solo: channels[slot].isSoloed = isOn
            case .mute: channels[slot].isMuted = isOn
            }
        }
    }

    mutating func setFaderValue(_ value: Int, slot: Int) {
        guard channels.indices.contains(slot) else { return }
        channels[slot].faderValue = value
    }

    mutating func resetForBankChange() {
        lcdBytes = Array(repeating: UInt8(ascii: " "), count: 112)
        for index in channels.indices {
            channels[index].faderValue = nil
            channels[index].panPosition = nil
            channels[index].trackName = ""
            channels[index].displayText = ""
            channels[index].isSoloed = false
            channels[index].isMuted = false
        }
    }

    private mutating func refreshLCDText() {
        for slot in channels.indices {
            channels[slot].trackName = text(in: slot * 7..<(slot + 1) * 7)
            let valueStart = 56 + slot * 7
            channels[slot].displayText = text(in: valueStart..<(valueStart + 7))
        }
    }

    private func text(in range: Range<Int>) -> String {
        String(bytes: lcdBytes[range], encoding: .ascii)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
