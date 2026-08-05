import SwiftUI

struct RelativeFaderView: View {
    let sensitivity: Double
    let accelerationProfile: AccelerationProfile
    let onOutput: (RelativeFaderOutput) -> Void

    @State private var processor = RelativeFaderProcessor()
    @State private var isTouching = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(
                        LinearGradient(
                            colors: [.indigo.opacity(0.85), .blue.opacity(0.55)],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )

                VStack(spacing: 12) {
                    Image(systemName: "arrow.up.and.down")
                        .font(.system(size: 44, weight: .medium))
                    Text(isTouching ? "Move vertically" : "Touch anywhere")
                        .font(.title2.weight(.semibold))
                    Text("CC 20 · Relative")
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.white)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        let timestamp = ProcessInfo.processInfo.systemUptime

                        if !isTouching {
                            isTouching = true
                            processor.begin(at: value.location.y, timestamp: timestamp)
                            return
                        }

                        if let output = processor.move(
                            to: value.location.y,
                            timestamp: timestamp,
                            sensitivity: sensitivity,
                            profile: accelerationProfile
                        ) {
                            onOutput(output)
                        }
                    }
                    .onEnded { _ in
                        processor.end()
                        isTouching = false
                    }
            )
            .accessibilityLabel("Relative MIDI fader")
            .accessibilityHint("Move vertically to send relative MIDI changes")
        }
        .frame(minHeight: 280)
    }
}
