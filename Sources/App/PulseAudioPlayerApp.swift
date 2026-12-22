import SwiftUI

@main
@MainActor
struct PulseAudioPlayerApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .task { model.restoreMonitoringIfNeeded() }
        }
    }
}
