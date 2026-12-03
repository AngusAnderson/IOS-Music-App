import Foundation
import Combine
import MusicKit

// MARK: - Repeat setting

enum RepeatSetting: String, CaseIterable {
    case off, all, one

    var next: RepeatSetting {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var musicKitMode: MusicPlayer.RepeatMode {
        switch self {
        case .off: return .none
        case .all: return .all
        case .one: return .one
        }
    }

    var systemImage: String {
        self == .one ? "repeat.1" : "repeat"
    }

    var label: String {
        switch self {
        case .off: return "Repeat off"
        case .all: return "Repeat all"
        case .one: return "Repeat one"
        }
    }
}

@MainActor
final class PlaybackService: ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var skippedTrackCount = 0
    @Published private(set) var activePlaylistName: String?

    @Published private(set) var isShuffleOn: Bool =
        UserDefaults.standard.bool(forKey: "shuffleEnabled")

    @Published private(set) var repeatSetting: RepeatSetting =
        RepeatSetting(
            rawValue: UserDefaults.standard.string(forKey: "repeatSetting") ?? ""
        ) ?? .off

    @Published var errorMessage: String?

    private var canPlayCatalogCached = false

    let player = ApplicationMusicPlayer.shared

    // MARK: - Play

    func play(
        node: PlaylistNode,
        traversal: PlaybackTraversal = .depthFirst,
        startingAt startTrack: PlaylistTrack? = nil
    ) async {
        guard !isLoading else {
            return
        }

        isLoading = true
        errorMessage = nil
        skippedTrackCount = 0

        defer {
            isLoading = false
        }

        do {
            try await checkPlaybackAccess()
            print("[Play] access ok")

            let allTracks = PlaylistTreeService.collectTracks(
                from: node,
                traversal: traversal
            )

            guard !allTracks.isEmpty else {
                throw PlaybackError.emptyPlaylist
            }

            let tracks = allTracks.filter { track in
                track.source != .sample
                    && !(track.musicItemID ?? "").isEmpty
            }

            guard !tracks.isEmpty else {
                throw PlaybackError.noSupportedTracks
            }

            print("[Play] tracks:", tracks.count)

            let songMap = try await resolveSongMap(for: tracks)

            let resolved: [(track: PlaylistTrack, song: Song)] = tracks.compactMap { track in
                guard
                    let id = track.musicItemID,
                    let song = songMap[id]
                else {
                    return nil
                }

                return (track, song)
            }

            print("[Play] resolved:", resolved.count, "of", tracks.count)

            skippedTrackCount = allTracks.count - resolved.count

            guard !resolved.isEmpty else {
                throw PlaybackError.noResolvedSongs
            }

            let startSong = startTrack.flatMap { start in
                resolved.first { $0.track.id == start.id }?.song
            }

            player.queue = ApplicationMusicPlayer.Queue(
                for: resolved.map(\.song),
                startingAt: startSong
            )

            applyPlaybackModes()

            activePlaylistName = node.name

            print("[Play] starting")
            try await player.play()
            print("[Play] playing, status:", player.state.playbackStatus)
        } catch {
            print("[Play] failed:", error)
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Transport

    func pause() {
        player.pause()
    }

    func resume() async {
        guard !isLoading else { return }

        errorMessage = nil

        guard !player.queue.entries.isEmpty else {
            errorMessage = "Choose a playlist to play first."
            return
        }

        do {
            try await player.play()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func togglePlayback() async {
        if player.state.playbackStatus == .playing {
            pause()
        } else {
            await resume()
        }
    }

    func skipToNext() async {
        guard !isLoading else {
            return
        }

        errorMessage = nil

        do {
            try await player.skipToNextEntry()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func skipToPrevious() async {
        guard !isLoading else {
            return
        }

        errorMessage = nil

        do {
            try await player.skipToPreviousEntry()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Shuffle & Repeat (new)

    private func applyPlaybackModes() {
        player.state.shuffleMode = isShuffleOn ? .songs : .off
        player.state.repeatMode = repeatSetting.musicKitMode
    }

    func toggleShuffle() {
        isShuffleOn.toggle()
        UserDefaults.standard.set(isShuffleOn, forKey: "shuffleEnabled")
        player.state.shuffleMode = isShuffleOn ? .songs : .off
    }

    func cycleRepeat() {
        repeatSetting = repeatSetting.next
        UserDefaults.standard.set(repeatSetting.rawValue, forKey: "repeatSetting")
        player.state.repeatMode = repeatSetting.musicKitMode
    }

    // MARK: - Access

    private func checkPlaybackAccess() async throws {
        let status: MusicAuthorization.Status

        if MusicAuthorization.currentStatus == .notDetermined {
            status = await MusicAuthorization.request()
        } else {
            status = MusicAuthorization.currentStatus
        }

        guard status == .authorized else {
            throw PlaybackError.permissionRequired
        }

        if canPlayCatalogCached {
            return
        }

        let subscription = try await MusicSubscription.current

        guard subscription.canPlayCatalogContent else {
            throw PlaybackError.subscriptionRequired
        }

        canPlayCatalogCached = true
    }

    // MARK: - Resolving songs

    private func resolveSongMap(
        for tracks: [PlaylistTrack]
    ) async throws -> [String: Song] {
        let cache = ArtworkCache.shared

        var found: [String: Song] = [:]
        var missingCatalog: [MusicItemID] = []
        var missingLibrary: [PlaylistTrack] = []

        for track in tracks {
            guard let raw = track.musicItemID else { continue }

            if let song = cache.song(for: raw) {
                found[raw] = song
                continue
            }

            switch track.source {
            case .catalog:
                missingCatalog.append(MusicItemID(raw))
            case .library:
                missingLibrary.append(track)
            case .sample:
                break
            }
        }

        print(
            "[Play] cache hits:", found.count,
            "missing catalog:", missingCatalog.count,
            "missing library:", missingLibrary.count
        )

        if !missingCatalog.isEmpty {
            let fetched = try await fetchSongsByID(missingCatalog)
            cache.remember(Array(fetched.values))

            for (id, song) in fetched {
                found[id.rawValue] = song
            }
        }

        if !missingLibrary.isEmpty {
            let playlistIDs = Set(
                missingLibrary.compactMap { $0.playlist?.appleMusicPlaylistID }
            )

            for id in playlistIDs {
                await cache.warm(playlistID: id)
            }

            var stillMissing: [PlaylistTrack] = []

            for track in missingLibrary {
                if let raw = track.musicItemID, let song = cache.song(for: raw) {
                    found[raw] = song
                } else {
                    stillMissing.append(track)
                }
            }

            if !stillMissing.isEmpty {
                print("[Play] falling back for", stillMissing.count, "song(s)")

                let ids = stillMissing
                    .compactMap { $0.musicItemID }
                    .map { MusicItemID($0) }

                let fallback = try await resolveLibrarySongs(
                    for: stillMissing,
                    ids: ids
                )

                cache.remember(Array(fallback.values))

                for (id, song) in fallback {
                    found[id.rawValue] = song
                }
            }
        }

        return found
    }

    private func fetchSongsByID(
        _ ids: [MusicItemID]
    ) async throws -> [MusicItemID: Song] {
        var seen = Set<MusicItemID>()

        let uniqueIDs = ids.filter { id in
            seen.insert(id).inserted
        }

        var songsByID: [MusicItemID: Song] = [:]

        let batchSize = 25

        for start in stride(
            from: 0,
            to: uniqueIDs.count,
            by: batchSize
        ) {
            let end = min(start + batchSize, uniqueIDs.count)
            let batch = Array(uniqueIDs[start..<end])

            let request = MusicCatalogResourceRequest<Song>(
                matching: \.id,
                memberOf: batch
            )

            let response = try await request.response()

            for song in response.items {
                songsByID[song.id] = song
            }
        }

        return songsByID
    }

    private func fetchLibrarySongsByID(
        _ ids: [MusicItemID]
    ) async throws -> [MusicItemID: Song] {
        var seen = Set<MusicItemID>()

        let uniqueIDs = ids.filter { id in
            seen.insert(id).inserted
        }

        var songsByID: [MusicItemID: Song] = [:]

        let batchSize = 25

        for start in stride(
            from: 0,
            to: uniqueIDs.count,
            by: batchSize
        ) {
            let end = min(start + batchSize, uniqueIDs.count)
            let batch = Array(uniqueIDs[start..<end])

            var request = MusicLibraryRequest<Song>()

            request.filter(
                matching: \.id,
                memberOf: batch
            )

            let response = try await request.response()

            var page = response.items

            for song in page {
                songsByID[song.id] = song
            }

            while page.hasNextBatch {
                guard let next = try await page.nextBatch() else {
                    break
                }

                for song in next {
                    songsByID[song.id] = song
                }

                page = next
            }
        }

        return songsByID
    }

    private func resolveLibrarySongs(
        for tracks: [PlaylistTrack],
        ids: [MusicItemID]
    ) async throws -> [MusicItemID: Song] {
        guard !ids.isEmpty else {
            return [:]
        }

        var songsByID = try await fetchLibrarySongsByID(ids)

        let wantedIDs = Set(ids)

        guard !wantedIDs.isSubset(of: Set(songsByID.keys)) else {
            return songsByID
        }

        let sourcePlaylistIDs = Set(
            tracks.compactMap { track -> String? in
                guard track.source == .library else {
                    return nil
                }

                return track.playlist?.appleMusicPlaylistID
            }
        )

        for rawPlaylistID in sourcePlaylistIDs {
            var request = MusicLibraryRequest<Playlist>()

            request.filter(
                matching: \.id,
                equalTo: MusicItemID(rawPlaylistID)
            )

            let response = try await request.response()

            guard let sourcePlaylist = response.items.first else {
                print("Source playlist not found:", rawPlaylistID)
                continue
            }

            let detailedPlaylist = try await sourcePlaylist.with(
                [.tracks],
                preferredSource: .library
            )

            guard var page = detailedPlaylist.tracks else {
                print("Source playlist has no loaded tracks:", rawPlaylistID)
                continue
            }

            while true {
                for item in page {
                    guard case let .song(song) = item else {
                        continue
                    }

                    if wantedIDs.contains(song.id) {
                        songsByID[song.id] = song
                    }
                }

                guard
                    page.hasNextBatch,
                    let nextPage = try await page.nextBatch()
                else {
                    break
                }

                page = nextPage
            }
        }

        print(
            "Library resolution:",
            songsByID.count,
            "matched songs for",
            wantedIDs.count,
            "unique saved IDs"
        )

        return songsByID
    }
}

// MARK: - Errors

private enum PlaybackError: LocalizedError {
    case permissionRequired
    case subscriptionRequired
    case emptyPlaylist
    case noSupportedTracks
    case noResolvedSongs

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            return """
            Allow this app to access Apple Music in Settings \
            before starting playback.
            """

        case .subscriptionRequired:
            return """
            This version of the app requires Apple Music \
            catalogue playback access.
            """

        case .emptyPlaylist:
            return "This playlist and its children contain no songs."

        case .noSupportedTracks:
            return """
            This playlist contains no supported music references. \
            Sample tracks cannot be played.
            """

        case .noResolvedSongs:
            return """
            None of the saved songs could be resolved from \
            Apple Music or your music library.
            """
        }
    }
}
