import Foundation

enum ShuffleStyle: String, CaseIterable, Identifiable {
    case standard
    case balanced

    static let storageKey = "shuffleStyle"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .balanced: return "Balanced"
        }
    }
}

enum QueueFilter: String, CaseIterable, Identifiable {
    case none
    case artist
    case album
    case folder
    case unplayed
    case often

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Everything"
        case .artist: return "Only this artist"
        case .album: return "Only this album"
        case .folder: return "Only this playlist"
        case .unplayed: return "Not played this week"
        case .often: return "Songs I play often"
        }
    }

    var systemImage: String {
        switch self {
        case .none: return "line.3.horizontal.decrease"
        case .artist: return "person"
        case .album: return "square.stack"
        case .folder: return "music.note.list"
        case .unplayed: return "clock.badge.questionmark"
        case .often: return "flame"
        }
    }
}

@MainActor
enum PlaylistOrdering {
    static func balanced(from node: PlaylistNode) -> [PlaylistTrack] {
        var groups: [[PlaylistTrack]] = []

        let own = node.sortedTracks
        if !own.isEmpty {
            groups.append(own.shuffled())
        }

        for child in node.sortedChildren {
            let tracks = PlaylistTreeService.collectTracks(from: child)
            if !tracks.isEmpty {
                groups.append(tracks.shuffled())
            }
        }

        var result: [PlaylistTrack] = []

        while !groups.isEmpty {
            let index = Int.random(in: 0..<groups.count)
            result.append(groups[index].removeFirst())

            if groups[index].isEmpty {
                groups.remove(at: index)
            }
        }

        return result
    }
}
