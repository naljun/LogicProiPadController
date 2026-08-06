import CoreMIDI
import SwiftUI

struct CCLabView: View {
    @EnvironmentObject private var midiManager: MIDIManager
    @StateObject private var presetStore = CCLabPresetStore()
    @State private var editingAssignment: CCLabAssignment?
    @State private var editingKeyswitchCell: KeyswitchCell?
    @State private var returnTasks: [CCLabControlID: Task<Void, Never>] = [:]
    @State private var instrumentValues: [MIDIMessageAddress: Int] = [:]
    @State private var nameInput = ""
    @State private var isSaveAsPresented = false
    @State private var isRenamePresented = false
    @State private var isDeletePresented = false
    @State private var pendingPresetID: UUID?
    @State private var noteLifecycle = KeyswitchNoteLifecycle()

    var body: some View {
        VStack(spacing: 14) {
            toolbar
            connectionSection
            HStack(spacing: 14) {
                verticalPads
                    .frame(maxWidth: .infinity)
                rightPanel
                    .frame(maxWidth: .infinity)
            }
        }
        .sheet(item: $editingAssignment) { assignment in
            CCLabAssignmentEditor(assignment: assignment) { updated in
                presetStore.updateAssignment(updated)
            }
        }
        .sheet(item: $editingKeyswitchCell) { cell in
            KeyswitchCellEditor(cell: cell) { updated in
                releaseNote(for: updated.id)
                presetStore.updateKeyswitchCell(updated)
            }
        }
        .alert("Save As", isPresented: $isSaveAsPresented) {
            TextField("Preset name", text: $nameInput)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                cancelAllReturns()
                releaseAllNotes()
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
                releaseAllNotes()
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
            if count == 0 {
                cancelAllReturns()
                releaseAllNotes()
            }
        }
        .onChange(of: midiManager.selectedDestinationID) { _, _ in releaseAllNotes() }
        .onChange(of: midiManager.isNetworkSessionEnabled) { _, enabled in
            if !enabled { releaseAllNotes() }
        }
        .onDisappear {
            cancelAllReturns()
            releaseAllNotes()
            midiManager.cancelNoteLearn()
        }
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
            Picker("Right Panel", selection: rightPanelModeBinding) {
                ForEach(CCLabRightPanelMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 150)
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
            Text(midiManager.lastTransportSend)
                .font(.caption2)
                .foregroundStyle(.secondary)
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

    @ViewBuilder
    private var rightPanel: some View {
        switch presetStore.draft.rightPanelMode {
        case .xy:
            xyPad
        case .keyswitchGrid:
            KeyswitchGridView(
                grid: presetStore.draft.keyswitchGrid,
                activeCellIDs: noteLifecycle.activeCellIDs,
                onGridChange: { presetStore.updateKeyswitchGrid($0) },
                onEdit: { editingKeyswitchCell = $0 },
                onPress: pressKeyswitch,
                onRelease: releaseKeyswitch
            )
        }
    }

    private var rightPanelModeBinding: Binding<CCLabRightPanelMode> {
        Binding(
            get: { presetStore.draft.rightPanelMode },
            set: { mode in
                releaseAllNotes()
                presetStore.updateRightPanelMode(mode)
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
        releaseAllNotes()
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

    private func pressKeyswitch(_ cell: KeyswitchCell) {
        send(noteLifecycle.press(cell))
    }

    private func releaseKeyswitch(_ cell: KeyswitchCell) {
        send(noteLifecycle.release(cell))
    }

    private func releaseNote(for id: UUID) {
        send(noteLifecycle.release(cellID: id))
    }

    private func releaseAllNotes() {
        send(noteLifecycle.releaseAll())
    }

    private func send(_ commands: [KeyswitchNoteCommand]) {
        for command in commands {
            midiManager.sendNote(
                channel: command.channel,
                note: command.note,
                velocity: command.velocity,
                isOn: command.isOn
            )
        }
    }
}

private struct KeyswitchGridView: View {
    let grid: KeyswitchGrid
    let activeCellIDs: Set<UUID>
    let onGridChange: (KeyswitchGrid) -> Void
    let onEdit: (KeyswitchCell) -> Void
    let onPress: (KeyswitchCell) -> Void
    let onRelease: (KeyswitchCell) -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Stepper("Rows \(grid.rows)", value: rowsBinding, in: 1...4)
                Stepper("Columns \(grid.columns)", value: columnsBinding, in: 1...4)
            }
            .font(.caption)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: grid.columns),
                spacing: 8
            ) {
                ForEach(grid.visibleCells) { cell in
                    KeyswitchCellView(
                        cell: cell,
                        isActive: activeCellIDs.contains(cell.id),
                        onEdit: { onEdit(cell) },
                        onPress: { onPress(cell) },
                        onRelease: { onRelease(cell) }
                    )
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var rowsBinding: Binding<Int> {
        Binding(
            get: { grid.rows },
            set: { value in
                var updated = grid
                updated.rows = value
                onGridChange(updated)
            }
        )
    }

    private var columnsBinding: Binding<Int> {
        Binding(
            get: { grid.columns },
            set: { value in
                var updated = grid
                updated.columns = value
                onGridChange(updated)
            }
        )
    }
}

private struct KeyswitchCellView: View {
    let cell: KeyswitchCell
    let isActive: Bool
    let onEdit: () -> Void
    let onPress: () -> Void
    let onRelease: () -> Void

    @State private var isTouching = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(isActive ? Color.orange.opacity(0.55) : Color.teal.opacity(0.18))
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: onEdit) {
                        Image(systemName: "gearshape")
                            .padding(8)
                    }
                    .buttonStyle(.borderless)
                }
                VStack(spacing: 5) {
                    Spacer()
                    Text(cell.name)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text(noteDescription)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(cell.note == nil ? .secondary : .primary)
                    Text("Ch \(cell.channel) · Vel \(cell.velocity) · \(cell.behavior.title)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !isTouching else { return }
                            isTouching = true
                            onPress()
                        }
                        .onEnded { _ in
                            guard isTouching else { return }
                            isTouching = false
                            onRelease()
                        }
                )
            }
            .padding(4)
        }
        .onDisappear {
            guard isTouching else { return }
            isTouching = false
            onRelease()
        }
    }

    private var noteDescription: String {
        guard let note = cell.note else { return "Unassigned" }
        return "\(Self.noteName(note)) · \(note)"
    }

    static func noteName(_ note: Int) -> String {
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        return "\(names[note % 12])\(note / 12 - 1)"
    }
}

private struct KeyswitchCellEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var midiManager: MIDIManager
    @State private var draft: KeyswitchCell
    let onSave: (KeyswitchCell) -> Void

    init(cell: KeyswitchCell, onSave: @escaping (KeyswitchCell) -> Void) {
        _draft = State(initialValue: cell)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Keyswitch") {
                    TextField("Name", text: $draft.name)
                    Stepper("MIDI Channel \(draft.channel)", value: $draft.channel, in: 1...16)
                    Picker("Behavior", selection: $draft.behavior) {
                        ForEach(KeyswitchBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                }
                Section("Note") {
                    Toggle("Assigned", isOn: noteAssignedBinding)
                    if let note = draft.note {
                        HStack {
                            Slider(value: noteBinding, in: 0...127, step: 1)
                            TextField("0…127", value: noteValueBinding, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 64)
                        }
                        Text("\(KeyswitchCellView.noteName(note)) · MIDI \(note)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(midiManager.isNoteLearnArmed ? "Waiting for Note On…" : "Learn Next Note On") {
                        if midiManager.isNoteLearnArmed {
                            midiManager.cancelNoteLearn()
                        } else {
                            midiManager.armNoteLearn()
                        }
                    }
                }
                Section("Velocity") {
                    HStack {
                        Slider(value: velocityBinding, in: 1...127, step: 1)
                        TextField("1…127", value: $draft.velocity, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 64)
                            .onChange(of: draft.velocity) { _, value in
                                draft.velocity = min(max(value, 1), 127)
                            }
                    }
                }
            }
            .navigationTitle(draft.name)
            .onChange(of: midiManager.learnedNoteEvent) { _, event in
                guard let event else { return }
                draft.channel = event.channel
                draft.note = event.note
                draft.velocity = event.velocity
            }
            .onDisappear { midiManager.cancelNoteLearn() }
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

    private var noteAssignedBinding: Binding<Bool> {
        Binding(
            get: { draft.note != nil },
            set: { draft.note = $0 ? (draft.note ?? 60) : nil }
        )
    }

    private var noteBinding: Binding<Double> {
        Binding(
            get: { Double(draft.note ?? 60) },
            set: { draft.note = min(max(Int($0.rounded()), 0), 127) }
        )
    }

    private var noteValueBinding: Binding<Int> {
        Binding(
            get: { draft.note ?? 60 },
            set: { draft.note = min(max($0, 0), 127) }
        )
    }

    private var velocityBinding: Binding<Double> {
        Binding(
            get: { Double(draft.velocity) },
            set: { draft.velocity = min(max(Int($0.rounded()), 1), 127) }
        )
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

    @State private var processor = RelativeXYGestureProcessor()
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
                            processor.begin(
                                x: value.location.x,
                                y: value.location.y,
                                timestamp: timestamp
                            )
                            onTouchBegan()
                            return
                        }
                        if let output = processor.move(
                            x: value.location.x,
                            y: value.location.y,
                            timestamp: timestamp,
                            xSensitivity: xAssignment.sensitivity,
                            xProfile: xAssignment.accelerationProfile,
                            ySensitivity: yAssignment.sensitivity,
                            yProfile: yAssignment.accelerationProfile
                        ) {
                            onXDelta(output.xMIDIDelta)
                            onYDelta(output.yMIDIDelta)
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
        processor.end()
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
