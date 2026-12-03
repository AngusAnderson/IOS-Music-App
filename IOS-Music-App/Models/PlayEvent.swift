import Foundation
import SwiftData

@Model
final class PlayEvent {
    var id: UUID
    var title: String
    var artistName: String
    var musicItemID: String?
    var duration: Double
    var listenedSeconds: Double?
    var playedAt: Date

    init(
        title: String,
        artistName: String,
        musicItemID: String? = nil,
        duration: Double = 0,
        listenedSeconds: Double? = nil,
        playedAt: Date = .now
    ) {
        self.id = UUID()
        self.title = title
        self.artistName = artistName
        self.musicItemID = musicItemID
        self.duration = duration
        self.listenedSeconds = listenedSeconds
        self.playedAt = playedAt
    }

    var effectiveListenSeconds: Double {
        listenedSeconds ?? duration
    }
}
