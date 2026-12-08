import SwiftUI
import SwiftData

@main struct MusicApp: App {
//    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var playback = PlaybackService.shared
    
    init() {
        let manifest = Bundle.main.infoDictionary?["UIApplicationSceneManifest"] ?? "none"
        let flat = String(describing: manifest).replacingOccurrences(of: "\n", with: " ")
        print("[Manifest]", flat)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(playback)
        }
        .modelContainer(AppContainer.shared)
    }
}
