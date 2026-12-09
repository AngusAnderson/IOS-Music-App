import Foundation
import Combine
import SwiftUI
import MusicKit
import SwiftData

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

// MARK: - User queue item

struct QueuedSong: Identifiable {
    let id = UUID()
    let song: Song
}

@MainActor
final class PlaybackService: ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var skippedTrackCount = 0
    @Published private(set) var activePlaylistName: String?
    
    static let shared = PlaybackService()

    @Published private(set) var isShuffleOn: Bool =
        UserDefaults.standard.bool(forKey: "shuffleEnabled")

    @Published private(set) var repeatSetting: RepeatSetting =
        RepeatSetting(
            rawValue: UserDefaults.standard.string(forKey: "repeatSetting") ?? ""
        ) ?? .off

    @Published private(set) var isArtistOnlyOn = false
    @Published private(set) var artistOnlyName: String?

    @Published private(set) var userQueue: [QueuedSong] = []
    @Published private(set) var stagedCount = 0
    @Published private(set) var toastMessage: String?

    @Published var errorMessage: String?
    
    @Published private(set) var activeFilter: QueueFilter = .none
    @Published private(set) var sleepTimerEndsAt: Date?
    @Published private(set) var sleepAtEndOfSong = false

    private var resolvedPairs: [(track: PlaylistTrack, song: Song)] = []
    private var queueIsPreShuffled = false
    private var sleepTask: Task<Void, Never>?

    private var shuffleStyle: ShuffleStyle {
        ShuffleStyle(
            rawValue: UserDefaults.standard.string(forKey: ShuffleStyle.storageKey) ?? ""
        ) ?? .standard
    }

    private var canPlayCatalogCached = false

    private var playlistSongs: [Song] = []

    private var stagedItems: [QueuedSong] = [] {
        didSet { stagedCount = stagedItems.count }
    }

    private var pendingInserts = 0
    private var cancellables = Set<AnyCancellable>()
    
    var availableFilters: [QueueFilter] {
        var result: [QueueFilter] = []

        if Set(playlistSongs.map(\.artistName)).count > 1 {
            result.append(.artist)
        }

        let albumKeys = Set(
            playlistSongs.compactMap { song in
                song.albumTitle.map { "\(song.artistName)|\($0)" }
            }
        )

        if currentSong?.albumTitle != nil, albumKeys.count > 1 {
            result.append(.album)
        }

        if Set(resolvedPairs.compactMap { $0.track.playlist?.id }).count > 1 {
            result.append(.folder)
        }

        result.append(.unplayed)
        result.append(.often)

        return result
    }
    
    var quickFilter: QueueFilter {
        if activeFilter != .none { return activeFilter }

        let available = availableFilters

        if available.contains(.artist) { return .artist }
        if available.contains(.album) { return .album }

        return .none
    }

    let player = ApplicationMusicPlayer.shared

    init() {
        player.queue.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.reconcileUserQueue() }
            }
            .store(in: &cancellables)

        Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { @MainActor in self?.reconcileUserQueue() }
            }
            .store(in: &cancellables)
    }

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

            let useBalanced = isShuffleOn
                && shuffleStyle == .balanced
                && startTrack == nil
                && !node.children.isEmpty

            let allTracks = useBalanced
                ? PlaylistOrdering.balanced(from: node)
                : PlaylistTreeService.collectTracks(from: node, traversal: traversal)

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

            playlistSongs = resolved.map(\.song)
            resolvedPairs = resolved
            activeFilter = .none
            queueIsPreShuffled = useBalanced
            isArtistOnlyOn = false
            artistOnlyName = nil

            player.queue = ApplicationMusicPlayer.Queue(
                for: resolved.map(\.song),
                startingAt: startSong
            )

            resetUserQueue()
            applyPlaybackModes()

            activePlaylistName = node.name

            print("[Play] starting")
            try await player.play()
            Haptics.play()
            print("[Play] playing, status:", player.state.playbackStatus)
        } catch {
            print("[Play] failed:", error)
            errorMessage = error.localizedDescription
            Haptics.error()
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
        Haptics.transport()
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

    // MARK: - Shuffle & Repeat

    private func applyPlaybackModes() {
        player.state.shuffleMode = (isShuffleOn && !queueIsPreShuffled) ? .songs : .off
        player.state.repeatMode = repeatSetting.musicKitMode
    }

    func toggleShuffle() {
        removeStagedEntries()
        stagedItems.removeAll()

        isShuffleOn.toggle()
        Haptics.toggle(isOn: isShuffleOn)
        UserDefaults.standard.set(isShuffleOn, forKey: "shuffleEnabled")
        queueIsPreShuffled = false
        player.state.shuffleMode = isShuffleOn ? .songs : .off

        stageIfNeeded()
    }

    func cycleRepeat() {
        repeatSetting = repeatSetting.next
        Haptics.toggle(isOn: repeatSetting != .off)
        UserDefaults.standard.set(repeatSetting.rawValue, forKey: "repeatSetting")
        player.state.repeatMode = repeatSetting.musicKitMode
    }

    // MARK: - Artist only

    private var currentSong: Song? {
        if case let .song(song)? = player.queue.currentEntry?.item {
            return song
        }

        return nil
    }

    func toggleArtistOnly() async {
        guard !isLoading else { return }

        errorMessage = nil

        guard let current = currentSong else {
            errorMessage = "Nothing is playing."
            return
        }

        let turningOn = !isArtistOnlyOn
        let songs: [Song]

        if turningOn {
            let artist = current.artistName
            songs = playlistSongs.filter { $0.artistName == artist }

            guard !songs.isEmpty else { return }

            artistOnlyName = artist
        } else {
            songs = playlistSongs
            artistOnlyName = nil
        }

        isArtistOnlyOn = turningOn
        activeFilter = turningOn ? .artist : .none
        Haptics.toggle(isOn: turningOn)

        await reshapeQueue(with: songs, current: current)

        showToast(
            turningOn
                ? "Only \(current.artistName)"
                : "Full queue restored"
        )
    }

    private func reshapeQueue(with songs: [Song], current: Song) async {
        guard
            let currentEntry = player.queue.currentEntry,
            let currentIndex = player.queue.entries.firstIndex(
                where: { $0.id == currentEntry.id }
            )
        else {
            return
        }

        removeStagedEntries()
        stagedItems.removeAll()

        let count = player.queue.entries.count

        if currentIndex + 1 < count {
            player.queue.entries.removeSubrange((currentIndex + 1)..<count)
        }

        if currentIndex > 0 {
            player.queue.entries.removeSubrange(0..<currentIndex)
        }

        let currentPosition = songs.firstIndex { $0.id == current.id }
            ?? songs.firstIndex {
                $0.title == current.title && $0.artistName == current.artistName
            }

        let upcoming: [Song]

        if let position = currentPosition {
            upcoming = Array(songs[(position + 1)...]) + Array(songs[..<position])
        } else {
            upcoming = songs
        }

        if !upcoming.isEmpty {
            do {
                try await player.queue.insert(upcoming, position: .tail)
            } catch {
                print("[ArtistOnly] insert failed:", error)
                errorMessage = error.localizedDescription
            }
        }

        stageIfNeeded()
    }
    
    // MARK: - Queue filters

    func setFilter(_ filter: QueueFilter) async {
        if filter == .artist {
            await toggleArtistOnly()
            return
        }

        guard !isLoading else { return }

        errorMessage = nil

        guard let current = currentSong else {
            errorMessage = "Nothing is playing."
            return
        }

        let target: QueueFilter =
            (filter == activeFilter || filter == .none) ? .none : filter

        var songs = playlistSongs
        var message = "Full queue restored"

        switch target {
        case .none, .artist:
            break

        case .folder:
            guard let owner = resolvedPairs
                .first(where: { $0.song.id == current.id })?
                .track.playlist
            else {
                showToast("This song isn't from a playlist")
                return
            }

            songs = resolvedPairs
                .filter { $0.track.playlist?.id == owner.id }
                .map(\.song)
            message = "Only \(owner.name)"

        case .unplayed:
            let recent = recentlyPlayedIDs(days: 7)

            songs = resolvedPairs
                .filter {
                    $0.song.id == current.id
                        || !recent.contains($0.song.id.rawValue)
                }
                .map(\.song)
            message = "Skipping songs played this week"

        case .often:
            let counts = playCounts()

            songs = resolvedPairs
                .filter {
                    $0.song.id == current.id
                        || (counts[$0.song.id.rawValue] ?? 0) >= 3
                }
                .map(\.song)
            message = "Songs you play often"
            
        case .album:
            guard let album = current.albumTitle else {
                showToast("No album info for this song")
                return
            }

            songs = playlistSongs.filter {
                $0.albumTitle == album && $0.artistName == current.artistName
            }
            message = "Only \(album)"
        }

        guard songs.count > 1 || target == .none else {
            showToast("Nothing else matches")
            Haptics.error()
            return
        }

        activeFilter = target
        isArtistOnlyOn = false
        artistOnlyName = nil

        Haptics.toggle(isOn: target != .none)

        await reshapeQueue(with: songs, current: current)
        showToast(message)
    }

    private func listenedEvents() -> [PlayEvent] {
        let all = (try? AppContainer.shared.mainContext.fetch(
            FetchDescriptor<PlayEvent>()
        )) ?? []

        return all.filter { $0.effectiveListenSeconds >= 30 }
    }

    private func recentlyPlayedIDs(days: Int) -> Set<String> {
        guard let cutoff = Calendar.current.date(
            byAdding: .day, value: -days, to: .now
        ) else {
            return []
        }

        return Set(
            listenedEvents()
                .filter { $0.playedAt >= cutoff }
                .compactMap(\.musicItemID)
        )
    }

    private func playCounts() -> [String: Int] {
        listenedEvents().reduce(into: [:]) { result, event in
            if let id = event.musicItemID {
                result[id, default: 0] += 1
            }
        }
    }

    // MARK: - Sleep timer

    func startSleepTimer(minutes: Int) {
        cancelSleepTimer(silently: true)

        let seconds = Double(minutes) * 60
        sleepTimerEndsAt = Date().addingTimeInterval(seconds)

        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finishSleepTimer()
        }

        Haptics.queued()
        showToast("Sleep timer: \(minutes) min")
    }

    func sleepAfterCurrentSong() {
        guard let startID = player.queue.currentEntry?.id else { return }

        cancelSleepTimer(silently: true)
        sleepAtEndOfSong = true

        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))

                guard let self, !Task.isCancelled else { return }

                if self.player.queue.currentEntry?.id != startID {
                    self.finishSleepTimer()
                    return
                }
            }
        }

        Haptics.queued()
        showToast("Stopping after this song")
    }

    func cancelSleepTimer(silently: Bool = false) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimerEndsAt = nil
        sleepAtEndOfSong = false

        if !silently {
            showToast("Sleep timer cancelled")
        }
    }

    private func finishSleepTimer() {
        player.pause()
        sleepTask = nil
        sleepTimerEndsAt = nil
        sleepAtEndOfSong = false
    }
    
    // MARK: - User queue

    enum QueuePosition {
        case next
        case last
    }

    func enqueue(_ track: PlaylistTrack, at position: QueuePosition) async {
        errorMessage = nil

        do {
            try await checkPlaybackAccess()

            guard
                track.source != .sample,
                let raw = track.musicItemID,
                !raw.isEmpty
            else {
                throw PlaybackError.noSupportedTracks
            }

            let songMap = try await resolveSongMap(for: [track])

            guard let song = songMap[raw] else {
                throw PlaybackError.noResolvedSongs
            }

            if player.queue.entries.isEmpty {
                playlistSongs = [song]
                isArtistOnlyOn = false
                artistOnlyName = nil
                resolvedPairs = [(track, song)]
                activeFilter = .none
                queueIsPreShuffled = false

                player.queue = ApplicationMusicPlayer.Queue(for: [song])
                resetUserQueue()
                applyPlaybackModes()
                try await player.prepareToPlay()
                showToast("Added to queue")
                Haptics.queued()
                return
            }

            let item = QueuedSong(song: song)

            switch position {
            case .next:
                userQueue.insert(item, at: 0)
                stagedItems.insert(item, at: 0)
                try await stage(item)
                showToast("Playing next")
                Haptics.queued()

            case .last:
                userQueue.append(item)

                if stagedItems.isEmpty {
                    stagedItems.append(item)
                    try await stage(item)
                }

                showToast("Added to queue")
                Haptics.queued()
            }
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    func clearUserQueue() {
        removeStagedEntries()
        stagedItems.removeAll()
        userQueue.removeAll()
        showToast("Queue cleared")
    }

    private func resetUserQueue() {
        stagedItems.removeAll()
        userQueue.removeAll()
    }

    private func stage(_ item: QueuedSong) async throws {
        pendingInserts += 1
        defer { pendingInserts -= 1 }

        try await insertStaged(item)
    }

    private func insertStaged(_ item: QueuedSong) async throws {
        do {
            try await player.queue.insert(item.song, position: .afterCurrentEntry)
        } catch {
            stagedItems.removeAll { $0.id == item.id }
            userQueue.removeAll { $0.id == item.id }
            throw error
        }
    }

    private func stageIfNeeded() {
        guard
            stagedItems.isEmpty,
            let head = userQueue.first,
            !player.queue.entries.isEmpty
        else {
            return
        }

        stagedItems.append(head)

        pendingInserts += 1

        Task {
            defer { pendingInserts -= 1 }

            do {
                try await insertStaged(head)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func reconcileUserQueue() {
        guard
            pendingInserts == 0,
            !userQueue.isEmpty || !stagedItems.isEmpty,
            let current = player.queue.currentEntry
        else {
            return
        }

        let entries = Array(player.queue.entries)

        guard let currentIndex = entries.firstIndex(where: { $0.id == current.id }) else {
            return
        }

        let nextIndex = currentIndex + 1

        while let first = stagedItems.first {
            if nextIndex < entries.count,
               entry(entries[nextIndex], matches: first.song) {
                break
            }

            stagedItems.removeFirst()
            userQueue.removeAll { $0.id == first.id }
        }

        stageIfNeeded()
    }

    private func entry(
        _ entry: MusicPlayer.Queue.Entry,
        matches song: Song
    ) -> Bool {
        if case let .song(entrySong)? = entry.item, entrySong.id == song.id {
            return true
        }

        return entry.title == song.title
    }

    private func removeStagedEntries() {
        guard
            !stagedItems.isEmpty,
            let current = player.queue.currentEntry
        else {
            return
        }

        let entries = Array(player.queue.entries)

        guard let currentIndex = entries.firstIndex(where: { $0.id == current.id }) else {
            return
        }

        var count = 0

        for (offset, item) in stagedItems.enumerated() {
            let index = currentIndex + 1 + offset

            guard
                index < entries.count,
                case let .song(song)? = entries[index].item,
                song.id == item.song.id
            else {
                break
            }

            count += 1
        }

        if count > 0 {
            player.queue.entries.removeSubrange(
                (currentIndex + 1)..<(currentIndex + 1 + count)
            )
        }
    }

    private func showToast(_ message: String) {
        withAnimation(.easeInOut(duration: 0.25)) {
            toastMessage = message
        }

        Task {
            try? await Task.sleep(for: .seconds(2))

            if toastMessage == message {
                withAnimation(.easeInOut(duration: 0.25)) {
                    toastMessage = nil
                }
            }
        }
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
                let extraIDs = importedPlaylistIDs().subtracting(playlistIDs)

                for id in extraIDs {
                    await cache.warm(playlistID: id)
                }

                var unresolved: [PlaylistTrack] = []

                for track in stillMissing {
                    if let raw = track.musicItemID, let song = cache.song(for: raw) {
                        found[raw] = song
                    } else {
                        unresolved.append(track)
                    }
                }

                stillMissing = unresolved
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
    
    private func importedPlaylistIDs() -> Set<String> {
        let descriptor = FetchDescriptor<PlaylistNode>(
            predicate: #Predicate { $0.appleMusicPlaylistID != nil }
        )

        let nodes = (try? AppContainer.shared.mainContext.fetch(descriptor)) ?? []

        return Set(nodes.compactMap { $0.appleMusicPlaylistID })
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
