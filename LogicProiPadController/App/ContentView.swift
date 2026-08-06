import SwiftUI

struct ContentView: View {
    @State private var appMode = AppMode.mcuMixer

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Picker("Mode", selection: $appMode) {
                    ForEach(AppMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if appMode == .mcuMixer {
                    MCUMixerView()
                } else {
                    CCLabView()
                }
            }
            .padding(24)
            .navigationTitle(appMode.title)
        }
    }

}

private enum AppMode: String, CaseIterable, Identifiable {
    case mcuMixer
    case ccLab

    var id: Self { self }

    var title: String {
        switch self {
        case .mcuMixer: "MCU Mixer"
        case .ccLab: "CC Lab"
        }
    }
}
