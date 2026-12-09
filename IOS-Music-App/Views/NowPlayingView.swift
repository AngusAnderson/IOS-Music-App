import SwiftUI
import MusicKit
import Combine

struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var playback: PlaybackService

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @ObservedObject private var playerState =
        ApplicationMusicPlayer.shared.state

    @State private var showingQueue = false

    private var isPlaying: Bool {
        playerState.playbackStatus == .playing
    }

    private var duration: TimeInterval? {
        if case let .song(song)? = queue.currentEntry?.item {
            return song.duration
        }

        return nil
    }
    
    private var filterCaption: String? {
        if let artist = playback.artistOnlyName {
            return "Only \(artist)"
        }

        return playback.activeFilter == .none ? nil : playback.activeFilter.title
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            header

            if let entry = queue.currentEntry {
                Spacer(minLength: 0)

                artwork(for: entry)

                titleBlock(for: entry)

                if let duration {
                    PlaybackScrubber(duration: duration)
                        .id(entry.id)
                }

                transportControls

                if let errorMessage = playback.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Spacer(minLength: 0)

                bottomBar
            } else {
                Spacer()

                ContentUnavailableView(
                    "Nothing Playing",
                    systemImage: "music.note.list",
                    description: Text("Start a playlist to see it here.")
                )

                Spacer()
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .glassSheet()
        .sheet(isPresented: $showingQueue) {
            PlaybackQueueView()
                .environmentObject(playback)
        }
        .onAppear { Haptics.prepare() }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            GlassIconButton(
                systemName: "chevron.down",
                label: "Close",
                size: 40
            ) {
                dismiss()
            }

            Spacer()

            if let name = playback.activePlaylistName {
                VStack(spacing: 2) {
                    Text("Playing from")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Text(name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .overlay(alignment: .bottom) {
                    if let caption = filterCaption {
                        Text(caption)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .lineLimit(1)
                            .fixedSize()
                            .offset(y: 16)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: filterCaption)
            }

            Spacer()

            PlaybackExtrasMenu()
                .frame(width: 40, height: 40)
        }
        .padding(.top, Theme.Spacing.l)
    }

    // MARK: - Artwork

    @ViewBuilder
    private func artwork(for entry: MusicPlayer.Queue.Entry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

        Group {
            if let artwork = entry.artwork {
                ArtworkImage(artwork, width: 320, height: 320)
                    .clipShape(shape)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 72))
                    .foregroundStyle(.secondary)
                    .frame(width: 320, height: 320)
                    .background(.thinMaterial, in: shape)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
        .scaleEffect(isPlaying ? 1 : 0.88)
        .animation(.spring(response: 0.45, dampingFraction: 0.75), value: isPlaying)
    }

    // MARK: - Title

    private func titleBlock(for entry: MusicPlayer.Queue.Entry) -> some View {
        VStack(spacing: 4) {
            Text(entry.title)
                .font(.title2.weight(.bold))
                .lineLimit(2)
                .multilineTextAlignment(.center)

            if let subtitle = entry.subtitle {
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Controls

    private var transportControls: some View {
        GlassContainer(spacing: Theme.Spacing.l) {
            HStack(spacing: 28) {
                GlassIconButton(
                    systemName: "backward.fill",
                    label: "Previous track",
                    size: 56
                ) {
                    Task { await playback.skipToPrevious() }
                }

                GlassIconButton(
                    systemName: isPlaying ? "pause.fill" : "play.fill",
                    label: isPlaying ? "Pause" : "Play",
                    size: 76
                ) {
                    Task { await playback.togglePlayback() }
                }

                GlassIconButton(
                    systemName: "forward.fill",
                    label: "Next track",
                    size: 56
                ) {
                    Task { await playback.skipToNext() }
                }
            }
        }
        .disabled(playback.isLoading)
    }

    private var bottomBar: some View {
        HStack {
            Spacer()

            GlassIconButton(
                systemName: "shuffle",
                label: playback.isShuffleOn ? "Shuffle on" : "Shuffle off",
                size: 48
            ) {
                playback.toggleShuffle()
            }
            .opacity(playback.isShuffleOn ? 1 : 0.45)
            .overlay(alignment: .bottom) { activeDot(playback.isShuffleOn) }

            Spacer()

            GlassIconButton(
                systemName: "list.bullet",
                label: "Queue",
                size: 48
            ) {
                showingQueue = true
            }

            Spacer()

            if playback.quickFilter != .none {
                let filter = playback.quickFilter
                let isOn = playback.activeFilter == filter

                GlassIconButton(
                    systemName: filter == .artist ? "music.mic" : filter.systemImage,
                    label: isOn ? "\(filter.title) on" : filter.title,
                    size: 48
                ) {
                    Task { await playback.setFilter(filter) }
                }
                .opacity(isOn ? 1 : 0.45)
                .overlay(alignment: .bottom) { activeDot(isOn) }
                .disabled(playback.isLoading)

                Spacer()
            }

            GlassIconButton(
                systemName: playback.repeatSetting.systemImage,
                label: playback.repeatSetting.label,
                size: 48
            ) {
                playback.cycleRepeat()
            }
            .opacity(playback.repeatSetting == .off ? 0.45 : 1)
            .overlay(alignment: .bottom) {
                activeDot(playback.repeatSetting != .off)
            }

            Spacer()
        }
    }

    @ViewBuilder
    private func activeDot(_ isActive: Bool) -> some View {
        if isActive {
            Circle()
                .fill(Theme.accent)
                .frame(width: 5, height: 5)
                .offset(y: 8)
        }
    }
}

// MARK: - Scrubber

private struct PlaybackScrubber: View {
    let duration: TimeInterval

    private let player = ApplicationMusicPlayer.shared
    private let ticker = Timer.publish(every: 0.5, on: .main, in: .common)
        .autoconnect()

    @State private var currentTime: TimeInterval = 0
    @State private var scrubTime: TimeInterval = 0
    @State private var isScrubbing = false

    private var displayTime: TimeInterval {
        isScrubbing ? scrubTime : currentTime
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Slider(
                value: Binding(
                    get: { displayTime },
                    set: { scrubTime = $0 }
                ),
                in: 0...max(duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubTime = currentTime
                        isScrubbing = true
                    } else {
                        player.playbackTime = scrubTime
                        currentTime = scrubTime
                        isScrubbing = false
                    }
                }
            )
            .tint(Theme.accent)

            HStack {
                Text(format(displayTime))
                Spacer()
                Text("-" + format(max(duration - displayTime, 0)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .onAppear {
            currentTime = player.playbackTime
        }
        .onReceive(ticker) { _ in
            guard !isScrubbing else { return }
            currentTime = player.playbackTime
        }
    }

    private func format(_ time: TimeInterval) -> String {
        let total = Int(time.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
