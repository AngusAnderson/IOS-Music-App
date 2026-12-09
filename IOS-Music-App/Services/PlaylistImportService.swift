import Foundation
import SwiftData
import MusicKit

@MainActor
struct PlaylistImportService {
    struct ImportResult {
        let name: String
        let importedSongs: Int
        let skippedItems: Int
    }

    struct SyncResult {
        let added: Int
        let removed: Int
        let updated: Int
        let total: Int

        var hasChanges: Bool { added > 0 || removed > 0 || updated > 0 }
    }

    func fetchPlaylists() async throws -> [Playlist] {
        try await requireAuthorization()

        let request = MusicLibraryRequest<Playlist>()
        let response = try await request.response()

        return try await allItems(in: response.items)
    }

    // MARK: - Import

    func importPlaylist(
        _ source: Playlist,
        into context: ModelContext
    ) async throws -> ImportResult {
        let existingNodes = try context.fetch(FetchDescriptor<PlaylistNode>())

        guard !existingNodes.contains(where: {
            $0.appleMusicPlaylistID == source.id.rawValue
        }) else {
            throw ImportError.alreadyImported
        }

        let songs = try await loadSongs(for: source)

        let nextIndex = (
            existingNodes
                .filter { $0.parent == nil }
                .map(\.sortIndex)
                .max() ?? -1
        ) + 1

        let node = PlaylistNode(
            name: source.name,
            sortIndex: nextIndex
        )
        node.appleMusicPlaylistID = source.id.rawValue
        node.lastSyncedAt = .now

        context.insert(node)

        var insertedTracks: [PlaylistTrack] = []

        for song in songs.songs {
            let track = PlaylistTrack(
                title: song.title,
                artistName: song.artistName,
                sortIndex: insertedTracks.count,
                musicItemID: song.id.rawValue,
                source: .library,
                isFromAppleMusic: true,
                albumTitle: song.albumTitle
            )

            context.insert(track)
            track.playlist = node
            insertedTracks.append(track)
        }

        do {
            try context.save()
        } catch {
            for track in insertedTracks {
                track.playlist = nil
                context.delete(track)
            }

            context.delete(node)
            throw error
        }

        return ImportResult(
            name: source.name,
            importedSongs: insertedTracks.count,
            skippedItems: songs.skipped
        )
    }

    // MARK: - Sync

    func sync(
        _ node: PlaylistNode,
        in context: ModelContext
    ) async throws -> SyncResult {
        guard let playlistID = node.appleMusicPlaylistID else {
            throw ImportError.notSyncable
        }

        try await requireAuthorization()

        var request = MusicLibraryRequest<Playlist>()
        request.filter(
            matching: \.id,
            equalTo: MusicItemID(playlistID)
        )

        let response = try await request.response()

        guard let remote = response.items.first else {
            throw ImportError.remotePlaylistMissing
        }

        let remoteSongs = try await loadSongs(for: remote).songs

        let nested = Self.ownedDescendantTracks(of: node)
        let allLocal = nested + node.sortedTracks

        let managed: [PlaylistTrack]
        let localOnly: [PlaylistTrack]

        if node.lastSyncedAt == nil {
            managed = allLocal
            localOnly = []
        } else {
            managed = allLocal.filter { $0.isFromAppleMusic }
            localOnly = allLocal.filter { !$0.isFromAppleMusic }
        }

        var pool: [String: [PlaylistTrack]] = [:]
        for track in managed {
            guard let id = track.musicItemID else { continue }
            pool[id, default: []].append(track)
        }

        var folders: [String: PlaylistNode] = [:]
        for child in node.sortedChildren where child.appleMusicPlaylistID == nil {
            let key = child.name.lowercased()
            if folders[key] == nil {
                folders[key] = child
            }
        }

        var nextIndexes: [UUID: Int] = [:]
        var ordered: [PlaylistTrack] = []
        var added = 0
        var updated = 0

        for song in remoteSongs {
            let id = song.id.rawValue

            if var matches = pool[id], !matches.isEmpty {
                let track = matches.removeFirst()
                pool[id] = matches

                if track.title != song.title {
                    track.title = song.title
                    updated += 1
                }
                if track.artistName != song.artistName {
                    track.artistName = song.artistName
                    updated += 1
                }
                if let album = song.albumTitle, track.albumTitle != album {
                    track.albumTitle = album
                }

                track.isFromAppleMusic = true
                ordered.append(track)
            } else {
                let artistKey = song.artistName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()

                let target = folders[artistKey] ?? node

                let track = PlaylistTrack(
                    title: song.title,
                    artistName: song.artistName,
                    musicItemID: id,
                    source: .library,
                    isFromAppleMusic: true,
                    albumTitle: song.albumTitle
                )

                context.insert(track)

                if target !== node {
                    let next = nextIndexes[target.id]
                        ?? ((target.tracks.map(\.sortIndex).max() ?? -1) + 1)

                    track.sortIndex = next
                    nextIndexes[target.id] = next + 1
                }

                track.playlist = target
                ordered.append(track)
                added += 1
            }
        }

        let leftovers = pool.values.joined()
        let withoutID = managed.filter { $0.musicItemID == nil }
        var removed = 0

        for track in Array(leftovers) + withoutID {
            context.delete(track)
            removed += 1
        }

        let direct = (ordered + localOnly).filter { $0.playlist === node }

        for (index, track) in direct.enumerated() {
            if track.sortIndex != index {
                track.sortIndex = index
            }
        }

        node.lastSyncedAt = .now

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        return SyncResult(
            added: added,
            removed: removed,
            updated: updated,
            total: ordered.count + localOnly.count
        )
    }

    private static func ownedDescendantTracks(
        of node: PlaylistNode
    ) -> [PlaylistTrack] {
        var result: [PlaylistTrack] = []

        for child in node.sortedChildren where child.appleMusicPlaylistID == nil {
            result.append(contentsOf: child.sortedTracks)
            result.append(contentsOf: ownedDescendantTracks(of: child))
        }

        return result
    }

    struct SyncAllResult {
        let playlistsSynced: Int
        let added: Int
        let removed: Int
        let updated: Int
        let failures: [String]

        var hasChanges: Bool { added > 0 || removed > 0 || updated > 0 }
    }

    func syncAll(
        in context: ModelContext,
        progress: ((Int, Int) -> Void)? = nil
    ) async throws -> SyncAllResult {
        let descriptor = FetchDescriptor<PlaylistNode>(
            predicate: #Predicate { $0.appleMusicPlaylistID != nil },
            sortBy: [SortDescriptor(\.name)]
        )

        let nodes = try context.fetch(descriptor)

        var synced = 0
        var added = 0
        var removed = 0
        var updated = 0
        var failures: [String] = []

        for (index, node) in nodes.enumerated() {
            progress?(index, nodes.count)

            do {
                let result = try await sync(node, in: context)
                synced += 1
                added += result.added
                removed += result.removed
                updated += result.updated
            } catch ImportError.permissionRequired {
                throw ImportError.permissionRequired
            } catch {
                failures.append("\(node.name): \(error.localizedDescription)")
            }
        }

        progress?(nodes.count, nodes.count)

        return SyncAllResult(
            playlistsSynced: synced,
            added: added,
            removed: removed,
            updated: updated,
            failures: failures
        )
    }

    // MARK: - Helpers

    private func requireAuthorization() async throws {
        let status = await MusicAuthorization.request()

        guard status == .authorized else {
            throw ImportError.permissionRequired
        }
    }

    private func loadSongs(
        for playlist: Playlist
    ) async throws -> (songs: [Song], skipped: Int) {
        let detailed = try await playlist.with(
            [.tracks],
            preferredSource: .library
        )

        guard let firstBatch = detailed.tracks else {
            throw ImportError.tracksUnavaliable
        }

        let items = try await allItems(in: firstBatch)

        var songs: [Song] = []
        var skipped = 0

        for item in items {
            if case let .song(song) = item {
                songs.append(song)
            } else {
                skipped += 1
            }
        }

        return (songs, skipped)
    }

    private func allItems<Item: MusicItem>(
        in firstBatch: MusicItemCollection<Item>
    ) async throws -> [Item] {
        var result = Array(firstBatch)
        var batch = firstBatch

        while batch.hasNextBatch {
            guard let next = try await batch.nextBatch() else { break }

            result.append(contentsOf: next)
            batch = next
        }

        return result
    }
}

private enum ImportError: LocalizedError {
    case permissionRequired
    case alreadyImported
    case tracksUnavaliable
    case notSyncable
    case remotePlaylistMissing

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            return "Allow Apple Music access before importing playlists."

        case .alreadyImported:
            return "This playlist has already been imported."

        case .tracksUnavaliable:
            return "The playlist's tracks could not be loaded."

        case .notSyncable:
            return "This playlist wasn't imported from Apple Music."

        case .remotePlaylistMissing:
            return "The playlist no longer exists in your Apple Music library."
        }
    }
}
