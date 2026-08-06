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

struct RelativeXYGestureOutput: Equatable {
    let deltaX: Double
    let deltaY: Double
    let velocity: Double
    let xSpeedGain: Double
    let ySpeedGain: Double
    let xMIDIDelta: Int
    let yMIDIDelta: Int
}

struct RelativeXYGestureProcessor {
    private var previousX: Double?
    private var previousY: Double?
    private var previousTimestamp: TimeInterval?
    private var xRemainder = 0.0
    private var yRemainder = 0.0

    private let deadZone = 0.15

    mutating func begin(x: Double, y: Double, timestamp: TimeInterval) {
        previousX = x
        previousY = y
        previousTimestamp = timestamp
        xRemainder = 0
        yRemainder = 0
    }

    mutating func move(
        x: Double,
        y: Double,
        timestamp: TimeInterval,
        xSensitivity: Double,
        xProfile: AccelerationProfile,
        ySensitivity: Double,
        yProfile: AccelerationProfile
    ) -> RelativeXYGestureOutput? {
        guard let previousX, let previousY, let previousTimestamp else {
            begin(x: x, y: y, timestamp: timestamp)
            return nil
        }

        let elapsed = max(timestamp - previousTimestamp, 1.0 / 240.0)
        let deltaX = x - previousX
        let deltaY = y - previousY
        let velocity = hypot(deltaX, deltaY) / elapsed
        let xSpeedGain = RelativeGestureProcessor.speedGain(for: velocity, profile: xProfile)
        let ySpeedGain = RelativeGestureProcessor.speedGain(for: velocity, profile: yProfile)

        self.previousX = x
        self.previousY = y
        self.previousTimestamp = timestamp

        let xMIDIDelta = Self.accumulate(
            delta: deltaX,
            sensitivity: xSensitivity,
            speedGain: xSpeedGain,
            direction: .positiveMovementIncreases,
            deadZone: deadZone,
            remainder: &xRemainder
        )
        let yMIDIDelta = Self.accumulate(
            delta: deltaY,
            sensitivity: ySensitivity,
            speedGain: ySpeedGain,
            direction: .negativeMovementIncreases,
            deadZone: deadZone,
            remainder: &yRemainder
        )

        return RelativeXYGestureOutput(
            deltaX: deltaX,
            deltaY: deltaY,
            velocity: velocity,
            xSpeedGain: xSpeedGain,
            ySpeedGain: ySpeedGain,
            xMIDIDelta: xMIDIDelta,
            yMIDIDelta: yMIDIDelta
        )
    }

    mutating func end() {
        previousX = nil
        previousY = nil
        previousTimestamp = nil
        xRemainder = 0
        yRemainder = 0
    }

    private static func accumulate(
        delta: Double,
        sensitivity: Double,
        speedGain: Double,
        direction: RelativeGestureDirection,
        deadZone: Double,
        remainder: inout Double
    ) -> Int {
        guard abs(delta) >= deadZone else { return 0 }
        remainder += delta * direction.multiplier * sensitivity * speedGain
        let midiDelta = Int(remainder.rounded(.towardZero))
        remainder -= Double(midiDelta)
        return midiDelta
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
