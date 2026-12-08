import SwiftData

enum AppContainer {
    static let shared: ModelContainer = {
        do {
            return try ModelContainer(
                for: PlaylistNode.self,
                PlaylistTrack.self,
                PlayEvent.self
            )
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()
}
