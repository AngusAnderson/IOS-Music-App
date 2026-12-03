import SwiftUI
import MusicKit

struct TrackListRow: View {
    let track: PlaylistTrack
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onPlay: () -> Void

    @ObservedObject private var artworkCache = ArtworkCache.shared

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @ObservedObject private var playerState =
        ApplicationMusicPlayer.shared.state

    @Environment(\.albumAccent) private var albumAccent
    
    @EnvironmentObject private var playback: PlaybackService

    private var isCurrent: Bool {
        guard
            let id = track.musicItemID,
            case let .song(song)? = queue.currentEntry?.item
        else {
            return false
        }

        return song.id.rawValue == id
    }

    private var isPlaying: Bool {
        playerState.playbackStatus == .playing
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            cover

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? albumAccent : Color.primary)
                    .lineLimit(1)

                Text(track.artistName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if isCurrent {
                AudioVisualiser(isPlaying: isPlaying, barCount: 3)
                    .frame(width: 16, height: 14)
            }
        }
        .padding(.vertical, Theme.Spacing.s)
        .padding(.horizontal, Theme.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.4)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Plays from this song")
        .task {
            artworkCache.request(for: track)
        }
        .trackActions(
            for: track,
            canMoveUp: canMoveUp,
            canMoveDown: canMoveDown
        )
        .rowSwipeActions(swipeActions)
    }

    @ViewBuilder
    private var cover: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        if let artwork = artworkCache.artwork(for: track) {
            ArtworkImage(artwork, width: 48, height: 48)
                .clipShape(shape)
        } else {
            Image(systemName: "music.note")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: 48, height: 48)
                .background(.thinMaterial, in: shape)
        }
    }
    
    private var hasQueue: Bool {
        !playback.userQueue.isEmpty
    }
    
    private var swipeActions: [RowSwipeAction] {
        var actions: [RowSwipeAction] = []
        
        if hasQueue {
            actions.append(
                RowSwipeAction(
                    title: "Play Next",
                    systemImage: "text.line.first.and.arrowtriangle.forward",
                    tint: .blue
                ) {
                    Task { await playback.enqueue(track, at: .next) }
                }
            )
        }
        
        actions.append(
            RowSwipeAction(
                title: "Add to Queue",
                systemImage: "text.append",
                tint: .orange
            ) {
                Task { await playback.enqueue(track, at: .last) }
            }
        )
        
        return actions
    }
}
