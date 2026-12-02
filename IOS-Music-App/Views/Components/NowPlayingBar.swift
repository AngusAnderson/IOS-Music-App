import SwiftUI
import MusicKit

struct NowPlayingBar: View {
    @EnvironmentObject private var playback: PlaybackService

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @ObservedObject private var playerState =
        ApplicationMusicPlayer.shared.state

    @State private var showingQueue = false

    private var isPlaying: Bool {
        playerState.playbackStatus == .playing
    }
    
    @State private var showingPlayer = false

    var body: some View {
        Group {
            if let entry = queue.currentEntry {
                GlassContainer(spacing: Theme.Spacing.s) {
                    HStack(spacing: Theme.Spacing.m) {
                        Button {
                            showingPlayer = true
                        } label: {
                            HStack(spacing: Theme.Spacing.m) {
                                artwork(for: entry)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)

                                    if let subtitle = entry.subtitle {
                                        Text(subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the now playing view")
                        
                        AudioVisualiser(isPlaying: isPlaying)
                            .frame(width: 24, height: 22)

                        GlassIconButton(
                            systemName: isPlaying ? "pause.fill" : "play.fill",
                            label: isPlaying ? "Pause" : "Resume",
                            size: 40
                        ) {
                            Task { await playback.togglePlayback() }
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 10)
                    .padding(.vertical, Theme.Spacing.s)
                    .background(
                        .regularMaterial,
                        in: RoundedRectangle(cornerRadius: 30, style: .continuous)
                    )
                    .glassSurface(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.s)
            }
        }
        .sheet(isPresented: $showingPlayer) {
            NowPlayingView()
                .environmentObject(playback)
        }
    }

    @ViewBuilder
    private func artwork(for entry: MusicPlayer.Queue.Entry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        if let artwork = entry.artwork {
            ArtworkImage(artwork, width: 44, height: 44)
                .clipShape(shape)
        } else {
            Image(systemName: "music.note")
                .frame(width: 44, height: 44)
                .background(.thinMaterial, in: shape)
        }
    }
}
