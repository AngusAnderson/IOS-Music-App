import Foundation
import SwiftData

@MainActor enum PlaylistSplitService {
    struct Result {
        let playlistsCreated: Int
        let playlistsReused: Int
        let songsMoved: Int
    }
    
    static func splitByArtist(
        _ node: PlaylistNode,
        in context: ModelContext
    ) throws -> Result {
        let tracks = node.sortedTracks
        
        guard !tracks.isEmpty else { throw SplitError.noSongs }
        
        var order: [String] = []
        var groups: [String: (name: String, tracks: [PlaylistTrack])] = [:]
        
        for track in tracks {
            let trimmed = track.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? "Unknown Artist" : trimmed
            let key = name.lowercased()
            
            if groups[key] == nil {
                order.append(key)
                groups[key] = (name, [])
            }
            
            groups[key]?.tracks.append(track)
        }
        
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
                
                var nextTrackIndex = (target.tracks.map(\.sortIndex).max() ?? -1) + 1
                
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
}

private enum SplitError: LocalizedError {
    case noSongs
    
    var errorDescription: String? {
        "This playlist has no songs of its own to split"
    }
}
