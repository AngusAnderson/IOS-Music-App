import Foundation
import Combine
import MusicKit

@MainActor
final class ArtworkCache: ObservableObject {
    static let shared = ArtworkCache()

    @Published private(set) var artwork: [String: Artwork] = [:]

    private var songs: [String: Song] = [:]
    private var requestedIDs: Set<String> = []
    private var pendingIDs: Set<MusicItemID> = []
    private var warmTasks: [String: Task<Bool, Never>] = [:]
    private var flushTask: Task<Void, Never>?

    private init() {}

    // MARK: - Lookup

    func artwork(for track: PlaylistTrack) -> Artwork? {
        guard let id = track.musicItemID else { return nil }
        return artwork[id]
    }

    func song(for id: String) -> Song? {
        songs[id]
    }

    func remember(_ list: [Song]) {
        var updated = artwork

        for song in list {
            songs[song.id.rawValue] = song

            if let art = song.artwork {
                updated[song.id.rawValue] = art
            }
        }

        artwork = updated
    }

    func invalidate(playlistID: String) {
        warmTasks[playlistID] = nil
    }

    // MARK: - Imported playlists (library IDs)

    func warm(playlistID: String) async {
        if let existing = warmTasks[playlistID] {
            _ = await existing.value
            return
        }

        let task = Task { await self.performWarm(playlistID: playlistID) }
        warmTasks[playlistID] = task

        let succeeded = await task.value

        if !succeeded {
            warmTasks[playlistID] = nil
        }
    }

    private func performWarm(playlistID: String) async -> Bool {
        do {
            var request = MusicLibraryRequest<Playlist>()
            request.filter(
                matching: \.id,
                equalTo: MusicItemID(playlistID)
            )

            let response = try await request.response()

            guard let playlist = response.items.first else {
                return false
            }

            let detailed = try await playlist.with(
                [.tracks],
                preferredSource: .library
            )

            guard var batch = detailed.tracks else { return false }

            ingest(batch)

            while batch.hasNextBatch {
                guard let next = try await batch.nextBatch() else { break }
                ingest(next)
                batch = next
            }

            print("[ArtworkCache] warmed playlist, \(songs.count) songs cached")
            return true
        } catch {
            print("[ArtworkCache] warm failed:", error)
            return false
        }
    }

    private func ingest(_ tracks: MusicItemCollection<Track>) {
        var songList: [Song] = []

        for track in tracks {
            if case let .song(song) = track {
                songList.append(song)
            }
        }

        remember(songList)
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
                remember(Array(response.items))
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
