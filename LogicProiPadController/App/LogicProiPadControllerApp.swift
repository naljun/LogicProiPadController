import SwiftUI

@main
struct LogicProiPadControllerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var midiManager = MIDIManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(midiManager)
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        midiManager.setNetworkSessionEnabled(true)
                    case .background:
                        midiManager.setNetworkSessionEnabled(false)
                    case .inactive:
                        break
                    @unknown default:
                        midiManager.setNetworkSessionEnabled(false)
                    }
                }
        }
    }
}
