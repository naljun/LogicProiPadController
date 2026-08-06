import Foundation

public enum BridgeLane: UInt8, Equatable {
    case control = 0
    case mcu = 1
    case instrument = 2
}

public enum BridgeProtocolConstants {
    public static let handshakePayload = Array("LPIC-BRIDGE-1".utf8)
    public static let handshakeAcknowledgementPayload = Array("LPIC-IPAD-1".utf8)
}

public struct BridgeFrame: Equatable {
    public let lane: BridgeLane
    public let payload: [UInt8]

    public init(lane: BridgeLane, payload: [UInt8]) {
        self.lane = lane
        self.payload = payload
    }
}

public enum BridgeFrameCodec {
    private static let prefix: [UInt8] = [0xF0, 0x7D, 0x4C, 0x50, 0x01]

    public static func hasFramePrefix(_ bytes: [UInt8]) -> Bool {
        bytes.starts(with: prefix)
    }

    public static func encode(lane: BridgeLane, payload: [UInt8]) -> [UInt8]? {
        guard !payload.isEmpty, payload.count <= 0x3FFF else { return nil }
        let length = payload.count
        let packed = pack(payload)
        let checksum = payload.reduce(0) { ($0 + Int($1)) & 0x7F }
        return prefix
            + [lane.rawValue, UInt8((length >> 7) & 0x7F), UInt8(length & 0x7F)]
            + packed
            + [UInt8(checksum), 0xF7]
    }

    public static func decode(_ bytes: [UInt8]) -> BridgeFrame? {
        guard bytes.count >= 11,
              Array(bytes.prefix(prefix.count)) == prefix,
              bytes.last == 0xF7,
              let lane = BridgeLane(rawValue: bytes[5]) else { return nil }

        let length = (Int(bytes[6]) << 7) | Int(bytes[7])
        guard length > 0 else { return nil }
        let packedLength = length + ((length + 6) / 7)
        guard bytes.count == prefix.count + 3 + packedLength + 2 else { return nil }

        let packed = Array(bytes[8..<(8 + packedLength)])
        guard let payload = unpack(packed, expectedCount: length) else { return nil }
        let checksum = payload.reduce(0) { ($0 + Int($1)) & 0x7F }
        guard bytes[8 + packedLength] == UInt8(checksum) else { return nil }
        return BridgeFrame(lane: lane, payload: payload)
    }

    private static func pack(_ bytes: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []
        for start in stride(from: 0, to: bytes.count, by: 7) {
            let group = bytes[start..<min(start + 7, bytes.count)]
            var mask: UInt8 = 0
            for (index, byte) in group.enumerated() where byte & 0x80 != 0 {
                mask |= 1 << index
            }
            result.append(mask)
            result.append(contentsOf: group.map { $0 & 0x7F })
        }
        return result
    }

    private static func unpack(_ bytes: [UInt8], expectedCount: Int) -> [UInt8]? {
        var result: [UInt8] = []
        var index = 0
        while index < bytes.count, result.count < expectedCount {
            let mask = bytes[index]
            index += 1
            let count = min(7, expectedCount - result.count)
            guard index + count <= bytes.count else { return nil }
            for bit in 0..<count {
                result.append(bytes[index] | (((mask >> bit) & 1) << 7))
                index += 1
            }
        }
        return result.count == expectedCount && index == bytes.count ? result : nil
    }
}

public struct BridgeFrameStreamDecoder {
    private var buffer: [UInt8] = []

    public var isCollectingFrame: Bool { !buffer.isEmpty }

    public init() {}

    public mutating func consume(_ bytes: [UInt8]) -> [BridgeFrame] {
        var frames: [BridgeFrame] = []
        for byte in bytes {
            if byte == 0xF0 {
                buffer = [byte]
            } else if !buffer.isEmpty {
                buffer.append(byte)
                if byte == 0xF7 {
                    if let frame = BridgeFrameCodec.decode(buffer) {
                        frames.append(frame)
                    }
                    buffer.removeAll(keepingCapacity: true)
                } else if buffer.count > 20_000 {
                    buffer.removeAll(keepingCapacity: true)
                }
            }
        }
        return frames
    }
}
