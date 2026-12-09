import Foundation
import SwiftData

enum MusicReferenceSource: String, Codable {
    case sample
    case catalog
    case library
}

@Model
final class PlaylistTrack {
    @Attribute(.unique)
    var id: UUID

    var title: String
    var artistName: String
    var albumTitle: String? = nil
    var sortIndex: Int

    var musicItemID: String?
    var sourceRawValue: String

    var isFromAppleMusic: Bool = false

    var playlist: PlaylistNode?

    init(
        title: String,
        artistName: String,
        sortIndex: Int = 0,
        musicItemID: String? = nil,
        source: MusicReferenceSource = .sample,
        isFromAppleMusic: Bool = false,
        albumTitle: String? = nil
    ) {
        self.id = UUID()
        self.title = title
        self.artistName = artistName
        self.albumTitle = albumTitle
        self.sortIndex = sortIndex
        self.musicItemID = musicItemID
        self.sourceRawValue = source.rawValue
        self.isFromAppleMusic = isFromAppleMusic
    }

    var source: MusicReferenceSource {
        get { MusicReferenceSource(rawValue: sourceRawValue) ?? .sample }
        set { sourceRawValue = newValue.rawValue }
    }
}
