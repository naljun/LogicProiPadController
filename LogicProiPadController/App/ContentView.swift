import SwiftUI

struct ContentView: View {
    @State private var appMode = AppMode.mcuMixer

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                if appMode == .mcuMixer {
                    MCUMixerView()
                } else {
                    CCLabView()
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Mode", selection: $appMode) {
                        ForEach(AppMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 320)
                }
            }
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
