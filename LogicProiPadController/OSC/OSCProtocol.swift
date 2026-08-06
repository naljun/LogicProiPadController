import Foundation

enum OSCArgument: Equatable {
    case float(Float)
    case int(Int32)
    case string(String)
}

struct OSCMessage: Equatable {
    let address: String
    let arguments: [OSCArgument]
}

enum OSCProtocol {
    static func relativeFloats(for delta: Int) -> [Float] {
        guard delta != 0 else { return [] }
        var remaining = delta
        var values: [Float] = []
        while remaining != 0 {
            let step = min(max(remaining, -127), 127)
            values.append(Float(step) / 127)
            remaining -= step
        }
        return values
    }

    static func encode(_ message: OSCMessage) -> Data? {
        guard message.address.first == "/" else { return nil }
        var data = Data()
        appendPaddedString(message.address, to: &data)

        let typeTags = "," + message.arguments.map { argument in
            switch argument {
            case .float: "f"
            case .int: "i"
            case .string: "s"
            }
        }.joined()
        appendPaddedString(typeTags, to: &data)

        for argument in message.arguments {
            switch argument {
            case let .float(value):
                appendUInt32(value.bitPattern, to: &data)
            case let .int(value):
                appendUInt32(UInt32(bitPattern: value), to: &data)
            case let .string(value):
                appendPaddedString(value, to: &data)
            }
        }
        return data
    }

    static func decode(_ data: Data) -> [OSCMessage] {
        decodePacket(data)
    }

    private static func decodePacket(_ data: Data) -> [OSCMessage] {
        guard !data.isEmpty else { return [] }
        if data.starts(with: Data("#bundle\0".utf8)) {
            return decodeBundle(data)
        }
        guard let message = decodeMessage(data) else { return [] }
        return [message]
    }

    private static func decodeBundle(_ data: Data) -> [OSCMessage] {
        var offset = 16
        var messages: [OSCMessage] = []
        while offset < data.count {
            guard let size = readUInt32(from: data, offset: &offset),
                  size > 0,
                  offset + Int(size) <= data.count else { return [] }
            let element = data.subdata(in: offset..<(offset + Int(size)))
            messages.append(contentsOf: decodePacket(element))
            offset += Int(size)
        }
        return messages
    }

    private static func decodeMessage(_ data: Data) -> OSCMessage? {
        var offset = 0
        guard let address = readPaddedString(from: data, offset: &offset),
              address.first == "/",
              let typeTags = readPaddedString(from: data, offset: &offset),
              typeTags.first == "," else { return nil }

        var arguments: [OSCArgument] = []
        for typeTag in typeTags.dropFirst() {
            switch typeTag {
            case "f":
                guard let bits = readUInt32(from: data, offset: &offset) else { return nil }
                arguments.append(.float(Float(bitPattern: bits)))
            case "i":
                guard let bits = readUInt32(from: data, offset: &offset) else { return nil }
                arguments.append(.int(Int32(bitPattern: bits)))
            case "s":
                guard let value = readPaddedString(from: data, offset: &offset) else { return nil }
                arguments.append(.string(value))
            default:
                return nil
            }
        }
        return OSCMessage(address: address, arguments: arguments)
    }

    private static func appendPaddedString(_ value: String, to data: inout Data) {
        data.append(contentsOf: value.utf8)
        data.append(0)
        while data.count % 4 != 0 { data.append(0) }
    }

    private static func readPaddedString(from data: Data, offset: inout Int) -> String? {
        guard offset < data.count,
              let terminator = data[offset...].firstIndex(of: 0) else { return nil }
        let stringData = data.subdata(in: offset..<terminator)
        guard let value = String(data: stringData, encoding: .utf8) else { return nil }
        offset = terminator + 1
        while offset % 4 != 0 { offset += 1 }
        guard offset <= data.count else { return nil }
        return value
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var bigEndian = value.bigEndian
        withUnsafeBytes(of: &bigEndian) { data.append(contentsOf: $0) }
    }

    private static func readUInt32(from data: Data, offset: inout Int) -> UInt32? {
        guard offset + 4 <= data.count else { return nil }
        let value = data[offset..<(offset + 4)].reduce(UInt32(0)) { partial, byte in
            (partial << 8) | UInt32(byte)
        }
        offset += 4
        return value
    }
}
