import Foundation

enum AccelerationProfile: String, CaseIterable, Identifiable {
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

struct RelativeFaderProcessor {
    private var previousY: Double?
    private var previousTimestamp: TimeInterval?
    private var remainder = 0.0

    private let slowVelocity = 40.0
    private let fastVelocity = 900.0
    private let deadZone = 0.15

    mutating func begin(at y: Double, timestamp: TimeInterval) {
        previousY = y
        previousTimestamp = timestamp
        remainder = 0
    }

    mutating func move(
        to y: Double,
        timestamp: TimeInterval,
        sensitivity: Double,
        profile: AccelerationProfile
    ) -> RelativeFaderOutput? {
        guard let previousY, let previousTimestamp else {
            begin(at: y, timestamp: timestamp)
            return nil
        }

        let elapsed = max(timestamp - previousTimestamp, 1.0 / 240.0)
        let deltaY = y - previousY
        let velocity = abs(deltaY) / elapsed
        let speedGain = Self.speedGain(for: velocity, profile: profile)

        self.previousY = y
        self.previousTimestamp = timestamp

        guard abs(deltaY) >= deadZone else {
            return RelativeFaderOutput(
                deltaY: deltaY,
                velocity: velocity,
                speedGain: speedGain,
                midiDelta: 0
            )
        }

        // UIKit/SwiftUI의 Y축은 아래 방향이 양수이므로 위로 움직일 때 증가하도록 반전한다.
        remainder += -deltaY * sensitivity * speedGain
        let midiDelta = Int(remainder.rounded(.towardZero))
        remainder -= Double(midiDelta)

        return RelativeFaderOutput(
            deltaY: deltaY,
            velocity: velocity,
            speedGain: speedGain,
            midiDelta: midiDelta
        )
    }

    mutating func end() {
        previousY = nil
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
