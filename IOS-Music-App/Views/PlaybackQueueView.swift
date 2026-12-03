import SwiftUI
import MusicKit

struct PlaybackQueueView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var playback: PlaybackService

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @ObservedObject private var playerState =
        ApplicationMusicPlayer.shared.state

    private var upcomingEntries: [MusicPlayer.Queue.Entry] {
        let entries = Array(queue.entries)

        guard
            let currentEntry = queue.currentEntry,
            let currentIndex = entries.firstIndex(
                where: { $0.id == currentEntry.id }
            )
        else {
            return []
        }

        let start = min(currentIndex + 1 + playback.stagedCount, entries.count)
        return Array(entries.dropFirst(start))
    }

    private var isPlaying: Bool {
        playerState.playbackStatus == .playing
    }

    var body: some View {
        NavigationStack {
            List {
                if let currentEntry = queue.currentEntry {
                    Section {
                        queueRow(currentEntry, isCurrent: true)
                        playbackControls
                    } header: {
                        Text("Now Playing")
                    }

                    if !playback.userQueue.isEmpty {
                        userQueueSection
                    }

                    Section {
                        if upcomingEntries.isEmpty {
                            Text("No more songs in the queue.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(upcomingEntries) { entry in
                                queueRow(entry)
                            }
                        }
                    } header: {
                        Text("Up Next")
                    }
                } else {
                    Section {
                        ContentUnavailableView(
                            "Nothing Playing",
                            systemImage: "music.note.list",
                            description: Text(
                                "Start a playlist to see its playback queue."
                            )
                        )
                    }
                }

                if let errorMessage = playback.errorMessage {
                    Section("Playback Error") {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }

                if playback.skippedTrackCount > 0 {
                    Section {
                        Text(
                            "\(playback.skippedTrackCount) track(s) "
                            + "could not be included."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.plain)
            .listRowSeparator(.hidden)
            .scrollContentBackground(.hidden)
            .navigationTitle("Playback Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .glassSheet()
    }

    // MARK: - User queue section

    private var userQueueSection: some View {
        Section {
            ForEach(playback.userQueue) { item in
                userQueueRow(item)
            }
        } header: {
            HStack {
                Text("Your Queue")

                Spacer()

                Button("Clear", role: .destructive) {
                    playback.clearUserQueue()
                }
                .font(.subheadline)
                .textCase(nil)
            }
        }
    }

    private func userQueueRow(_ item: QueuedSong) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return HStack(spacing: Theme.Spacing.m) {
            if let artwork = item.song.artwork {
                ArtworkImage(artwork, width: 52, height: 52)
                    .clipShape(shape)
            } else {
                Image(systemName: "music.note")
                    .frame(width: 52, height: 52)
                    .background(.thinMaterial, in: shape)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.song.title)
                    .font(.subheadline)
                    .lineLimit(2)

                Text(item.song.artistName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.clear)
    }

    // MARK: - Playback controls

    private var playbackControls: some View {
        GlassContainer(spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.l) {
                Spacer()

                GlassIconButton(
                    systemName: "backward.end.fill",
                    label: "Previous track"
                ) {
                    Task { await playback.skipToPrevious() }
                }

                GlassIconButton(
                    systemName: isPlaying ? "pause.fill" : "play.fill",
                    label: isPlaying ? "Pause" : "Resume",
                    size: 64
                ) {
                    Task { await playback.togglePlayback() }
                }

                GlassIconButton(
                    systemName: "forward.end.fill",
                    label: "Next track"
                ) {
                    Task { await playback.skipToNext() }
                }

                Spacer()
            }
        }
        .disabled(playback.isLoading)
        .listRowBackground(Color.clear)
        .padding(.vertical, Theme.Spacing.s)
    }

    // MARK: - Queue entry row

    private func queueRow(
        _ entry: MusicPlayer.Queue.Entry,
        isCurrent: Bool = false
    ) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            artwork(for: entry)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.subheadline)
                    .fontWeight(isCurrent ? .semibold : .regular)
                    .lineLimit(2)

                if let subtitle = entry.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Current track")
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func artwork(for entry: MusicPlayer.Queue.Entry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        if let artwork = entry.artwork {
            ArtworkImage(artwork, width: 52, height: 52)
                .clipShape(shape)
        } else {
            Image(systemName: "music.note")
                .frame(width: 52, height: 52)
                .background(.thinMaterial, in: shape)
        }
    }
}
