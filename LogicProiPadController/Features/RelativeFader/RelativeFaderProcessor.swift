import Foundation

enum AccelerationProfile: String, CaseIterable, Identifiable, Codable {
    case precise
    case balanced
    case fast

    var id: Self { self }

    var title: String {
        switch self {
        case .precise: "Precise"
        case .balanced: "Balanced"
        case .fast: "Fast"
        }
    }

    var minimumGain: Double {
        switch self {
        case .precise: 0.15
        case .balanced: 0.25
        case .fast: 0.40
        }
    }

    var maximumGain: Double {
        switch self {
        case .precise: 1.50
        case .balanced: 2.50
        case .fast: 4.00
        }
    }
}

struct RelativeFaderOutput: Equatable {
    let deltaY: Double
    let velocity: Double
    let speedGain: Double
    let midiDelta: Int
}

enum RelativeGestureDirection {
    case positiveMovementIncreases
    case negativeMovementIncreases

    var multiplier: Double {
        switch self {
        case .positiveMovementIncreases: 1
        case .negativeMovementIncreases: -1
        }
    }
}

struct RelativeGestureProcessor {
    private var previousCoordinate: Double?
    private var previousTimestamp: TimeInterval?
    private var remainder = 0.0

    private let deadZone = 0.15

    mutating func begin(at coordinate: Double, timestamp: TimeInterval) {
        previousCoordinate = coordinate
        previousTimestamp = timestamp
        remainder = 0
    }

    mutating func move(
        to coordinate: Double,
        timestamp: TimeInterval,
        sensitivity: Double,
        profile: AccelerationProfile,
        direction: RelativeGestureDirection
    ) -> RelativeFaderOutput? {
        guard let previousCoordinate, let previousTimestamp else {
            begin(at: coordinate, timestamp: timestamp)
            return nil
        }

        let elapsed = max(timestamp - previousTimestamp, 1.0 / 240.0)
        let delta = coordinate - previousCoordinate
        let velocity = abs(delta) / elapsed
        let speedGain = Self.speedGain(for: velocity, profile: profile)

        self.previousCoordinate = coordinate
        self.previousTimestamp = timestamp

        guard abs(delta) >= deadZone else {
            return RelativeFaderOutput(
                deltaY: delta,
                velocity: velocity,
                speedGain: speedGain,
                midiDelta: 0
            )
        }

        remainder += delta * direction.multiplier * sensitivity * speedGain
        let midiDelta = Int(remainder.rounded(.towardZero))
        remainder -= Double(midiDelta)

        return RelativeFaderOutput(
            deltaY: delta,
            velocity: velocity,
            speedGain: speedGain,
            midiDelta: midiDelta
        )
    }

    mutating func end() {
        previousCoordinate = nil
        previousTimestamp = nil
        remainder = 0
    }

    static func speedGain(
        for velocity: Double,
        profile: AccelerationProfile
    ) -> Double {
        let normalized = min(
            max((velocity - 40) / (900 - 40), 0),
            1
        )
        let smooth = normalized * normalized * (3 - 2 * normalized)
        return profile.minimumGain
            + smooth * (profile.maximumGain - profile.minimumGain)
    }
}

struct RelativeRangeScaler {
    private var remainder = 0.0

    mutating func scale(delta: Double, extent: Double, range: Int) -> Int {
        guard extent > 0, range > 0 else { return 0 }
        remainder += delta / extent * Double(range)
        let epsilon = remainder >= 0 ? 1e-9 : -1e-9
        let scaledDelta = Int((remainder + epsilon).rounded(.towardZero))
        remainder -= Double(scaledDelta)
        return scaledDelta
    }

    mutating func reset() {
        remainder = 0
    }
}

struct RelativeFaderProcessor {
    private var processor = RelativeGestureProcessor()

    mutating func begin(at y: Double, timestamp: TimeInterval) {
        processor.begin(at: y, timestamp: timestamp)
    }

    mutating func move(
        to y: Double,
        timestamp: TimeInterval,
        sensitivity: Double,
        profile: AccelerationProfile
    ) -> RelativeFaderOutput? {
        processor.move(
            to: y,
            timestamp: timestamp,
            sensitivity: sensitivity,
            profile: profile,
            direction: .negativeMovementIncreases
        )
    }

    mutating func end() {
        processor.end()
    }

    static func speedGain(
        for velocity: Double,
        profile: AccelerationProfile
    ) -> Double {
        RelativeGestureProcessor.speedGain(for: velocity, profile: profile)
    }
}
