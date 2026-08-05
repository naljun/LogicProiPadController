struct RelativeMIDIEncoder {
    static func values(for delta: Int) -> [UInt8] {
        guard delta != 0 else { return [] }

        let direction = delta > 0 ? 1 : -1
        var remaining = abs(delta)
        var values: [UInt8] = []

        while remaining > 0 {
            let step = min(remaining, 63)
            values.append(direction > 0 ? UInt8(step) : UInt8(128 - step))
            remaining -= step
        }

        return values
    }
}
