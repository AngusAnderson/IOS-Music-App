import Foundation
import SwiftData
import MusicKit

@MainActor enum PlaylistSplitService {
    struct Result {
        let playlistsCreated: Int
        let playlistsReused: Int
        let songsMoved: Int
    }

    private struct Group {
        let name: String
        var tracks: [PlaylistTrack]
    }

    // MARK: - Checks used by the UI

    static func hasSingleArtist(_ node: PlaylistNode) -> Bool {
        guard !node.tracks.isEmpty else { return false }

        let names = Set(
            node.tracks.map { artistName(for: $0).lowercased() }
        )

        return names.count == 1
    }

    // MARK: - Split by artist

    static func splitByArtist(
        _ node: PlaylistNode,
        in context: ModelContext
    ) throws -> Result {
        let tracks = node.sortedTracks
        guard !tracks.isEmpty else { throw SplitError.noSongs }

        let (order, groups) = group(tracks) { artistName(for: $0) }

        return try apply(order: order, groups: groups, to: node, in: context)
    }

    // MARK: - Split by album

    static func splitByAlbum(
        _ node: PlaylistNode,
        in context: ModelContext
    ) async throws -> Result {
        let tracks = node.sortedTracks

        guard !tracks.isEmpty else { throw SplitError.noSongs }
        guard hasSingleArtist(node) else { throw SplitError.notSingleArtist }

        await fillAlbumTitles(for: tracks, in: context)

        let (order, groups) = group(tracks) { track in
            let title = (track.albumTitle ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            return title.isEmpty ? "Unknown Album" : title
        }

        return try apply(order: order, groups: groups, to: node, in: context)
    }

    // MARK: - Shared

    private static func artistName(for track: PlaylistTrack) -> String {
        let trimmed = track.artistName
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return trimmed.isEmpty ? "Unknown Artist" : trimmed
    }

    private static func group(
        _ tracks: [PlaylistTrack],
        by name: (PlaylistTrack) -> String
    ) -> ([String], [String: Group]) {
        var order: [String] = []
        var groups: [String: Group] = [:]

        for track in tracks {
            let groupName = name(track)
            let key = groupName.lowercased()

            if groups[key] == nil {
                order.append(key)
                groups[key] = Group(name: groupName, tracks: [])
            }

            groups[key]?.tracks.append(track)
        }

        return (order, groups)
    }

    private static func apply(
        order: [String],
        groups: [String: Group],
        to node: PlaylistNode,
        in context: ModelContext
    ) throws -> Result {
        var existing: [String: PlaylistNode] = [:]
        for child in node.children {
            existing[child.name.lowercased()] = child
        }

        var nextChildIndex = (node.children.map(\.sortIndex).max() ?? -1) + 1
        var created = 0
        var reused = 0
        var moved = 0

        do {
            for key in order {
                guard let group = groups[key] else { continue }

                let target: PlaylistNode

                if let match = existing[key] {
                    target = match
                    reused += 1
                } else {
                    let child = PlaylistNode(
                        name: group.name,
                        sortIndex: nextChildIndex
                    )
                    nextChildIndex += 1

                    context.insert(child)
                    child.parent = node

                    target = child
                    existing[key] = child
                    created += 1
                }

                var nextTrackIndex =
                    (target.tracks.map(\.sortIndex).max() ?? -1) + 1

                for track in group.tracks {
                    track.playlist = target
                    track.sortIndex = nextTrackIndex
                    nextTrackIndex += 1
                    moved += 1
                }
            }

            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        return Result(
            playlistsCreated: created,
            playlistsReused: reused,
            songsMoved: moved
        )
    }

    // MARK: - Album titles for songs imported before albums were stored

    private static func fillAlbumTitles(
        for tracks: [PlaylistTrack],
        in context: ModelContext
    ) async {
        let cache = ArtworkCache.shared

        func resolve() {
            for track in tracks where track.albumTitle == nil {
                guard
                    let id = track.musicItemID,
                    let album = cache.song(for: id)?.albumTitle
                else {
                    continue
                }

                track.albumTitle = album
            }
        }

        resolve()

        guard tracks.contains(where: { $0.albumTitle == nil }) else { return }

        let descriptor = FetchDescriptor<PlaylistNode>(
            predicate: #Predicate { $0.appleMusicPlaylistID != nil }
        )

        let ids = Set(
            ((try? context.fetch(descriptor)) ?? [])
                .compactMap { $0.appleMusicPlaylistID }
        )

        for id in ids {
            await cache.warm(playlistID: id)
        }

        resolve()
    }
}

private enum SplitError: LocalizedError {
    case noSongs
    case notSingleArtist

    var errorDescription: String? {
        switch self {
        case .noSongs:
            return "This playlist has no songs of its own to split"
        case .notSingleArtist:
            return "Album folders are only available when a playlist has one artist"
        }
    }
}
