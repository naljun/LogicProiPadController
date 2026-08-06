import Combine
import Foundation

enum CCLabControlID: String, CaseIterable, Codable, Identifiable {
    case pad1
    case pad2
    case pad3
    case pad4
    case xAxis
    case yAxis

    var id: Self { self }

    var defaultName: String {
        return switch self {
        case .pad1: "Pad 1"
        case .pad2: "Pad 2"
        case .pad3: "Pad 3"
        case .pad4: "Pad 4"
        case .xAxis: "X"
        case .yAxis: "Y"
        }
    }
}

enum CCLabSignalKind: String, CaseIterable, Codable, Identifiable {
    case controlChange
    case pitchBend

    var id: Self { self }
    var title: String { self == .controlChange ? "CC" : "Pitch Bend" }
}

enum CCLabReleaseMode: String, CaseIterable, Codable, Identifiable {
    case hold
    case returnToValue

    var id: Self { self }
    var title: String { self == .hold ? "Hold" : "Return" }
}

enum CCLabReturnCurve: String, CaseIterable, Codable, Identifiable {
    case linear
    case easeIn
    case easeOut
    case easeInOut

    var id: Self { self }

    var title: String {
        switch self {
        case .linear: "Linear"
        case .easeIn: "Ease In"
        case .easeOut: "Ease Out"
        case .easeInOut: "Ease In-Out"
        }
    }

    func progress(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return switch self {
        case .linear: t
        case .easeIn: t * t
        case .easeOut: 1 - (1 - t) * (1 - t)
        case .easeInOut: t * t * (3 - 2 * t)
        }
    }
}

struct CCLabAssignment: Codable, Equatable, Identifiable {
    let id: CCLabControlID
    var name: String
    var channel: Int
    var signalKind: CCLabSignalKind
    var controller: Int
    var sensitivity: Double
    var accelerationProfile: AccelerationProfile
    var releaseMode: CCLabReleaseMode
    var returnTarget: Int
    var returnDuration: Double
    var returnCurve: CCLabReturnCurve

    var midiAddress: MIDIMessageAddress? {
        let signal: MIDISignal = signalKind == .controlChange
            ? .controlChange(controller: UInt8(clamping: controller))
            : .pitchBend
        return MIDIMessageAddress(channel: channel, signal: signal)
    }

    var detailText: String {
        switch signalKind {
        case .controlChange: "Ch \(channel) · CC \(controller)"
        case .pitchBend: "Ch \(channel) · PB"
        }
    }
}

struct CCLabPreset: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var assignments: [CCLabAssignment]

    static let defaultPreset = CCLabPreset(
        id: UUID(),
        name: "Default",
        assignments: [
            assignment(.pad1, controller: 1),
            assignment(.pad2, controller: 11),
            assignment(.pad3, controller: 21),
            assignment(.pad4, controller: 2),
            assignment(.xAxis, controller: 1),
            assignment(.yAxis, controller: 11)
        ]
    )

    func assignment(for id: CCLabControlID) -> CCLabAssignment {
        assignments.first(where: { $0.id == id })
            ?? Self.assignment(id, controller: 0)
    }

    mutating func update(_ assignment: CCLabAssignment) {
        if let index = assignments.firstIndex(where: { $0.id == assignment.id }) {
            assignments[index] = assignment
        } else {
            assignments.append(assignment)
        }
    }

    private static func assignment(_ id: CCLabControlID, controller: Int) -> CCLabAssignment {
        CCLabAssignment(
            id: id,
            name: id.defaultName,
            channel: 1,
            signalKind: .controlChange,
            controller: controller,
            sensitivity: 0.08,
            accelerationProfile: .balanced,
            releaseMode: .hold,
            returnTarget: 64,
            returnDuration: 0.5,
            returnCurve: .easeOut
        )
    }
}

enum CCLabReturnEngine {
    static func deltas(
        from start: Int,
        to target: Int,
        frameCount: Int,
        curve: CCLabReturnCurve
    ) -> [Int] {
        guard frameCount > 0 else { return [] }
        var previous = start
        return (1...frameCount).map { frame in
            let progress = curve.progress(Double(frame) / Double(frameCount))
            let value = Int((Double(start) + Double(target - start) * progress).rounded())
            defer { previous = value }
            return value - previous
        }
    }
}

@MainActor
final class CCLabPresetStore: ObservableObject {
    @Published private(set) var presets: [CCLabPreset]
    @Published private(set) var selectedPresetID: UUID
    @Published var draft: CCLabPreset

    private let defaults: UserDefaults
    private let presetsKey = "ccLab.presets.v1"
    private let selectionKey = "ccLab.selectedPreset.v1"

    var isDirty: Bool {
        guard let saved = presets.first(where: { $0.id == selectedPresetID }) else { return true }
        return saved != draft
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let decoded = defaults.data(forKey: presetsKey)
            .flatMap { try? JSONDecoder().decode([CCLabPreset].self, from: $0) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let loadedPresets = decoded ?? [.defaultPreset]
        let storedID = defaults.string(forKey: selectionKey).flatMap(UUID.init(uuidString:))
        let selected = loadedPresets.first(where: { $0.id == storedID }) ?? loadedPresets[0]
        presets = loadedPresets
        selectedPresetID = selected.id
        draft = selected
    }

    func updateAssignment(_ assignment: CCLabAssignment) {
        draft.update(assignment)
    }

    func save() {
        guard let index = presets.firstIndex(where: { $0.id == selectedPresetID }) else { return }
        presets[index] = draft
        persist()
    }

    func saveAs(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var copy = draft
        copy = CCLabPreset(id: UUID(), name: trimmed, assignments: copy.assignments)
        presets.append(copy)
        selectedPresetID = copy.id
        draft = copy
        persist()
    }

    func rename(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draft.name = trimmed
        save()
    }

    func select(_ id: UUID, discardChanges: Bool) {
        guard discardChanges || !isDirty,
              let preset = presets.first(where: { $0.id == id }) else { return }
        selectedPresetID = id
        draft = preset
        persistSelection()
    }

    func deleteSelected() {
        guard presets.count > 1,
              let index = presets.firstIndex(where: { $0.id == selectedPresetID }) else { return }
        presets.remove(at: index)
        let replacement = presets[min(index, presets.count - 1)]
        selectedPresetID = replacement.id
        draft = replacement
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presets) {
            defaults.set(data, forKey: presetsKey)
        }
        persistSelection()
    }

    private func persistSelection() {
        defaults.set(selectedPresetID.uuidString, forKey: selectionKey)
    }
}
