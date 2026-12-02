import Foundation
import Combine
import MusicKit

@MainActor
final class ArtworkCache: ObservableObject {
    static let shared = ArtworkCache()

    @Published private(set) var artwork: [String: Artwork] = [:]

    private var requestedIDs: Set<String> = []
    private var pendingIDs: Set<MusicItemID> = []
    private var warmedPlaylists: Set<String> = []
    private var flushTask: Task<Void, Never>?

    private init() {}

    // MARK: - Lookup

    func artwork(for track: PlaylistTrack) -> Artwork? {
        guard let id = track.musicItemID else { return nil }
        return artwork[id]
    }

    // MARK: - Imported playlists (library IDs)

    func warm(playlistID: String) async {
        guard !warmedPlaylists.contains(playlistID) else { return }
        warmedPlaylists.insert(playlistID)

        do {
            var request = MusicLibraryRequest<Playlist>()
            request.filter(
                matching: \.id,
                equalTo: MusicItemID(playlistID)
            )

            let response = try await request.response()

            guard let playlist = response.items.first else {
                warmedPlaylists.remove(playlistID)
                return
            }

            let detailed = try await playlist.with(
                [.tracks],
                preferredSource: .library
            )

            guard var batch = detailed.tracks else { return }

            ingest(batch)

            while batch.hasNextBatch {
                guard let next = try await batch.nextBatch() else { break }
                ingest(next)
                batch = next
            }

            print("[ArtworkCache] warmed playlist, \(artwork.count) covers cached")
        } catch {
            warmedPlaylists.remove(playlistID)
            print("[ArtworkCache] warm failed:", error)
        }
    }

    private func ingest(_ tracks: MusicItemCollection<Track>) {
        var updated = artwork

        for track in tracks {
            if case let .song(song) = track, let art = song.artwork {
                updated[song.id.rawValue] = art
            }
        }

        artwork = updated
    }

    // MARK: - Catalog songs added from search

    func request(for track: PlaylistTrack) {
        guard
            track.source == .catalog,
            let id = track.musicItemID,
            artwork[id] == nil,
            !requestedIDs.contains(id)
        else {
            return
        }

        requestedIDs.insert(id)
        pendingIDs.insert(MusicItemID(id))
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }

        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            await self?.flush()
        }
    }

    private func flush() async {
        let ids = Array(pendingIDs)
        pendingIDs.removeAll()
        flushTask = nil

        for chunk in ids.chunked(into: 100) {
            do {
                let request = MusicCatalogResourceRequest<Song>(
                    matching: \.id,
                    memberOf: chunk
                )

                let response = try await request.response()
                var updated = artwork

                for song in response.items {
                    if let art = song.artwork {
                        updated[song.id.rawValue] = art
                    }
                }

                artwork = updated
            } catch {
                print("[ArtworkCache] catalog request failed:", error)

                for id in chunk {
                    requestedIDs.remove(id.rawValue)
                }
            }
        }
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
