import SwiftUI

@main
struct LogicProiPadControllerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var midiManager = MIDIManager()
    @StateObject private var oscManager = OSCManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(midiManager)
                .environmentObject(oscManager)
                .onAppear { oscManager.setEnabled(true) }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        midiManager.setNetworkSessionEnabled(true)
                        oscManager.setEnabled(true)
                    case .background:
                        midiManager.setNetworkSessionEnabled(false)
                        oscManager.setEnabled(false)
                    case .inactive:
                        break
                    @unknown default:
                        midiManager.setNetworkSessionEnabled(false)
                        oscManager.setEnabled(false)
                    }
                }
        }
    }
}
