import CoreMIDI
import SwiftUI

struct CCLabView: View {
    @EnvironmentObject private var midiManager: MIDIManager
    @StateObject private var presetStore = CCLabPresetStore()
    @State private var editingAssignment: CCLabAssignment?
    @State private var returnTasks: [CCLabControlID: Task<Void, Never>] = [:]
    @State private var instrumentValues: [MIDIMessageAddress: Int] = [:]
    @State private var nameInput = ""
    @State private var isSaveAsPresented = false
    @State private var isRenamePresented = false
    @State private var isDeletePresented = false
    @State private var pendingPresetID: UUID?

    var body: some View {
        VStack(spacing: 14) {
            toolbar
            connectionSection
            HStack(spacing: 14) {
                verticalPads
                    .frame(maxWidth: .infinity)
                xyPad
                    .frame(maxWidth: .infinity)
            }
        }
        .sheet(item: $editingAssignment) { assignment in
            CCLabAssignmentEditor(assignment: assignment) { updated in
                presetStore.updateAssignment(updated)
            }
        }
        .alert("Save As", isPresented: $isSaveAsPresented) {
            TextField("Preset name", text: $nameInput)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                cancelAllReturns()
                presetStore.saveAs(name: nameInput)
            }
        }
        .alert("Rename Preset", isPresented: $isRenamePresented) {
            TextField("Preset name", text: $nameInput)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { presetStore.rename(to: nameInput) }
        }
        .alert("Delete Preset?", isPresented: $isDeletePresented) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                cancelAllReturns()
                presetStore.deleteSelected()
            }
        }
        .confirmationDialog("Unsaved Changes", isPresented: unsavedDialogBinding) {
            Button("Save and Switch") {
                presetStore.save()
                selectPendingPreset()
            }
            Button("Discard and Switch", role: .destructive) {
                selectPendingPreset()
            }
            Button("Cancel", role: .cancel) { pendingPresetID = nil }
        }
        .onChange(of: midiManager.networkConnectionCount) { _, count in
            if count == 0 { cancelAllReturns() }
        }
        .onDisappear { cancelAllReturns() }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(presetStore.presets) { preset in
                    Button {
                        requestPresetSelection(preset.id)
                    } label: {
                        if preset.id == presetStore.selectedPresetID {
                            Label(preset.name, systemImage: "checkmark")
                        } else {
                            Text(preset.name)
                        }
                    }
                }
            } label: {
                Label(presetStore.draft.name + (presetStore.isDirty ? " •" : ""), systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.bordered)

            Button("Save") { presetStore.save() }
                .disabled(!presetStore.isDirty)
            Button("Save As") {
                nameInput = presetStore.draft.name + " Copy"
                isSaveAsPresented = true
            }
            Button("Rename") {
                nameInput = presetStore.draft.name
                isRenamePresented = true
            }
            Button("Delete", role: .destructive) { isDeletePresented = true }
                .disabled(presetStore.presets.count == 1)

            Spacer()
            Text("Relative gesture · Relative or Instrument CC output")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var connectionSection: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(midiManager.networkConnectionCount > 0 ? Color.green : Color.orange)
                .frame(width: 10, height: 10)
            Text(midiManager.networkConnectionCount > 0 ? "Network MIDI connected" : "Waiting for Mac")
                .font(.subheadline)
            Spacer()
            Picker("MIDI Output", selection: $midiManager.selectedDestinationID) {
                Text("Not selected").tag(MIDIEndpointRef?.none)
                ForEach(midiManager.destinations) { destination in
                    Text(destination.name).tag(Optional(destination.id))
                }
            }
            .frame(maxWidth: 280)
            Button("Refresh") { midiManager.refreshDestinations() }
        }
    }

    private var verticalPads: some View {
        HStack(spacing: 8) {
            ForEach([CCLabControlID.pad1, .pad2, .pad3, .pad4]) { id in
                let assignment = presetStore.draft.assignment(for: id)
                RelativeVerticalPad(
                    assignment: assignment,
                    feedbackValue: displayedValue(for: assignment),
                    onSettings: { editingAssignment = assignment },
                    onTouchBegan: { cancelReturns(for: assignment) },
                    onDelta: { send(delta: $0, assignment: assignment) },
                    onTouchEnded: { startReturn(for: assignment) }
                )
            }
        }
    }

    private var xyPad: some View {
        let xAssignment = presetStore.draft.assignment(for: .xAxis)
        let yAssignment = presetStore.draft.assignment(for: .yAxis)
        return RelativeXYPad(
            xAssignment: xAssignment,
            yAssignment: yAssignment,
            xValue: displayedValue(for: xAssignment),
            yValue: displayedValue(for: yAssignment),
            onEditX: { editingAssignment = xAssignment },
            onEditY: { editingAssignment = yAssignment },
            onTouchBegan: {
                cancelReturns(for: xAssignment)
                cancelReturns(for: yAssignment)
            },
            onXDelta: { send(delta: $0, assignment: xAssignment) },
            onYDelta: { send(delta: $0, assignment: yAssignment) },
            onTouchEnded: {
                startReturn(for: xAssignment)
                startReturn(for: yAssignment)
            }
        )
    }

    private var unsavedDialogBinding: Binding<Bool> {
        Binding(
            get: { pendingPresetID != nil },
            set: { if !$0 { pendingPresetID = nil } }
        )
    }

    private func feedbackValue(for assignment: CCLabAssignment) -> Int? {
        assignment.midiAddress.flatMap { midiManager.genericFeedbackValues[$0] }
    }

    private func displayedValue(for assignment: CCLabAssignment) -> Int? {
        guard assignment.signalKind == .controlChange,
              assignment.outputMode == .instrument,
              let address = assignment.midiAddress else {
            return feedbackValue(for: assignment)
        }
        return instrumentValues[address] ?? min(max(assignment.initialValue, 0), 127)
    }

    private func send(delta: Int, assignment: CCLabAssignment) {
        guard let address = assignment.midiAddress else { return }
        if assignment.signalKind == .controlChange, assignment.outputMode == .instrument {
            let current = instrumentValues[address] ?? min(max(assignment.initialValue, 0), 127)
            let next = CCLabInstrumentValueEngine.nextValue(current: current, delta: delta)
            guard next != current else { return }
            instrumentValues[address] = next
            midiManager.sendAbsoluteCC(address: address, value: next)
        } else {
            midiManager.sendRelativeMIDI(address: address, delta: delta)
        }
    }

    private func startReturn(for assignment: CCLabAssignment) {
        guard assignment.signalKind == .controlChange,
              assignment.releaseMode == .returnToValue,
              let startValue = displayedValue(for: assignment),
              assignment.midiAddress != nil else { return }

        cancelReturns(for: assignment)
        let target = min(max(assignment.returnTarget, 0), 127)
        let duration = min(max(assignment.returnDuration, 0.1), 5)
        returnTasks[assignment.id] = Task { @MainActor in
            let frameCount = max(Int(duration * 60), 1)
            let deltas = CCLabReturnEngine.deltas(
                from: startValue,
                to: target,
                frameCount: frameCount,
                curve: assignment.returnCurve
            )
            for delta in deltas {
                guard !Task.isCancelled else { return }
                if delta != 0 {
                    send(delta: delta, assignment: assignment)
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func cancelReturns(for assignment: CCLabAssignment) {
        guard let address = assignment.midiAddress else {
            cancelReturn(for: assignment.id)
            return
        }
        for candidate in presetStore.draft.assignments where candidate.midiAddress == address {
            cancelReturn(for: candidate.id)
        }
    }

    private func cancelReturn(for id: CCLabControlID) {
        returnTasks[id]?.cancel()
        returnTasks[id] = nil
    }

    private func cancelAllReturns() {
        for task in returnTasks.values { task.cancel() }
        returnTasks.removeAll()
    }

    private func requestPresetSelection(_ id: UUID) {
        guard id != presetStore.selectedPresetID else { return }
        cancelAllReturns()
        if presetStore.isDirty {
            pendingPresetID = id
        } else {
            presetStore.select(id, discardChanges: true)
        }
    }

    private func selectPendingPreset() {
        guard let pendingPresetID else { return }
        presetStore.select(pendingPresetID, discardChanges: true)
        self.pendingPresetID = nil
    }
}

private struct RelativeVerticalPad: View {
    let assignment: CCLabAssignment
    let feedbackValue: Int?
    let onSettings: () -> Void
    let onTouchBegan: () -> Void
    let onDelta: (Int) -> Void
    let onTouchEnded: () -> Void

    @State private var processor = RelativeGestureProcessor()
    @State private var isTouching = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.indigo.opacity(isTouching ? 0.28 : 0.16))
                if let feedbackValue {
                    Rectangle()
                        .fill(.orange)
                        .frame(height: 3)
                        .offset(y: markerOffset(value: feedbackValue, height: geometry.size.height))
                }
                VStack(spacing: 6) {
                    Button(action: onSettings) {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(.borderless)
                    Text(assignment.name).font(.headline).lineLimit(1)
                    Text(assignment.detailText).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "arrow.up.and.down")
                        .font(.title2)
                    Spacer()
                    Text(feedbackValue.map(String.init) ?? "?")
                        .font(.title3.monospacedDigit())
                }
                .padding(10)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let timestamp = ProcessInfo.processInfo.systemUptime
                        if !isTouching {
                            isTouching = true
                            processor.begin(at: value.location.y, timestamp: timestamp)
                            onTouchBegan()
                            return
                        }
                        if let output = processor.move(
                            to: value.location.y,
                            timestamp: timestamp,
                            sensitivity: assignment.sensitivity,
                            profile: assignment.accelerationProfile,
                            direction: .negativeMovementIncreases
                        ) {
                            onDelta(output.midiDelta)
                        }
                    }
                    .onEnded { _ in finishTouch() }
            )
        }
        .onDisappear { finishTouch() }
    }

    private func markerOffset(value: Int, height: CGFloat) -> CGFloat {
        let usableHeight = max(height - 40, 1)
        return usableHeight / 2 - CGFloat(value) / 127 * usableHeight
    }

    private func finishTouch() {
        guard isTouching else { return }
        processor.end()
        isTouching = false
        onTouchEnded()
    }
}

private struct RelativeXYPad: View {
    let xAssignment: CCLabAssignment
    let yAssignment: CCLabAssignment
    let xValue: Int?
    let yValue: Int?
    let onEditX: () -> Void
    let onEditY: () -> Void
    let onTouchBegan: () -> Void
    let onXDelta: (Int) -> Void
    let onYDelta: (Int) -> Void
    let onTouchEnded: () -> Void

    @State private var xProcessor = RelativeGestureProcessor()
    @State private var yProcessor = RelativeGestureProcessor()
    @State private var isTouching = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(.blue.opacity(isTouching ? 0.28 : 0.16))
                if let xValue, let yValue {
                    Path { path in
                        let point = crosshairPoint(x: xValue, y: yValue, size: geometry.size)
                        path.move(to: CGPoint(x: point.x, y: 0))
                        path.addLine(to: CGPoint(x: point.x, y: geometry.size.height))
                        path.move(to: CGPoint(x: 0, y: point.y))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: point.y))
                    }
                    .stroke(.orange, lineWidth: 2)
                }
                VStack {
                    HStack {
                        Button("X · \(xAssignment.detailText)", action: onEditX)
                        Spacer()
                        Button("Y · \(yAssignment.detailText)", action: onEditY)
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Image(systemName: "move.3d")
                        .font(.system(size: 38))
                    Text("Relative XY")
                        .font(.headline)
                    Text("X \(xValue.map(String.init) ?? "?") · Y \(yValue.map(String.init) ?? "?")")
                        .font(.subheadline.monospacedDigit())
                    Spacer()
                }
                .padding(12)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let timestamp = ProcessInfo.processInfo.systemUptime
                        if !isTouching {
                            isTouching = true
                            xProcessor.begin(at: value.location.x, timestamp: timestamp)
                            yProcessor.begin(at: value.location.y, timestamp: timestamp)
                            onTouchBegan()
                            return
                        }
                        if let xOutput = xProcessor.move(
                            to: value.location.x,
                            timestamp: timestamp,
                            sensitivity: xAssignment.sensitivity,
                            profile: xAssignment.accelerationProfile,
                            direction: .positiveMovementIncreases
                        ) {
                            onXDelta(xOutput.midiDelta)
                        }
                        if let yOutput = yProcessor.move(
                            to: value.location.y,
                            timestamp: timestamp,
                            sensitivity: yAssignment.sensitivity,
                            profile: yAssignment.accelerationProfile,
                            direction: .negativeMovementIncreases
                        ) {
                            onYDelta(yOutput.midiDelta)
                        }
                    }
                    .onEnded { _ in finishTouch() }
            )
        }
        .onDisappear { finishTouch() }
    }

    private func crosshairPoint(x: Int, y: Int, size: CGSize) -> CGPoint {
        CGPoint(
            x: CGFloat(x) / 127 * size.width,
            y: (1 - CGFloat(y) / 127) * size.height
        )
    }

    private func finishTouch() {
        guard isTouching else { return }
        xProcessor.end()
        yProcessor.end()
        isTouching = false
        onTouchEnded()
    }
}

private struct CCLabAssignmentEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CCLabAssignment
    let onSave: (CCLabAssignment) -> Void

    init(assignment: CCLabAssignment, onSave: @escaping (CCLabAssignment) -> Void) {
        _draft = State(initialValue: assignment)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Assign") {
                    TextField("Name", text: $draft.name)
                    Stepper("MIDI Channel \(draft.channel)", value: $draft.channel, in: 1...16)
                    Picker("Signal", selection: $draft.signalKind) {
                        ForEach(CCLabSignalKind.allCases) { Text($0.title).tag($0) }
                    }
                    if draft.signalKind == .controlChange {
                        Stepper("CC \(draft.controller)", value: $draft.controller, in: 0...127)
                        Picker("Output", selection: $draft.outputMode) {
                            ForEach(CCLabCCOutputMode.allCases) { Text($0.title).tag($0) }
                        }
                        if draft.outputMode == .instrument {
                            HStack {
                                Text("Initial Value")
                                Slider(value: initialValueBinding, in: 0...127, step: 1)
                                TextField("0…127", value: $draft.initialValue, format: .number)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 64)
                                    .onChange(of: draft.initialValue) { _, value in
                                        draft.initialValue = min(max(value, 0), 127)
                                    }
                            }
                            Text("Sends absolute CC values for instrument MIDI input. Disconnect Network from Mackie Control input while testing.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Every increment returns immediately to Pitch Bend center.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Gesture") {
                    HStack {
                        Text("Sensitivity")
                        Slider(value: $draft.sensitivity, in: 0.02...0.20)
                        Text(draft.sensitivity, format: .number.precision(.fractionLength(2)))
                    }
                    Picker("Acceleration", selection: $draft.accelerationProfile) {
                        ForEach(AccelerationProfile.allCases) { Text($0.title).tag($0) }
                    }
                }
                if draft.signalKind == .controlChange {
                    Section("Release") {
                        Picker("Mode", selection: $draft.releaseMode) {
                            ForEach(CCLabReleaseMode.allCases) { Text($0.title).tag($0) }
                        }
                        if draft.releaseMode == .returnToValue {
                            Stepper("Target \(draft.returnTarget)", value: $draft.returnTarget, in: 0...127)
                            HStack {
                                Text("Duration")
                                Slider(value: $draft.returnDuration, in: 0.1...5, step: 0.1)
                                Text("\(draft.returnDuration, specifier: "%.1f")s")
                            }
                            Picker("Curve", selection: $draft.returnCurve) {
                                ForEach(CCLabReturnCurve.allCases) { Text($0.title).tag($0) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(draft.id.defaultName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(draft)
                        dismiss()
                    }
                }
            }
        }
    }

    private var initialValueBinding: Binding<Double> {
        Binding(
            get: { Double(draft.initialValue) },
            set: { draft.initialValue = min(max(Int($0.rounded()), 0), 127) }
        )
    }
}
