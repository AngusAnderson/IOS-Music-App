import SwiftUI
import SwiftData
import MusicKit

struct PlaylistDetailView: View {
    let node: PlaylistNode

    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<PlaylistNode> { $0.pinnedAt != nil })
    private var pinnedNodes: [PlaylistNode]

    @State private var showPlaylistEditorSheet = false
    @State private var showingRenameSheet = false
    @State private var showingAddSongsSheet = false
    @State private var isSyncing = false
    @State private var syncMessage: String?

    @EnvironmentObject private var playback: PlaybackService

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @ObservedObject private var playerState =
        ApplicationMusicPlayer.shared.state

    @AppStorage(PlaybackTraversal.storageKey)
    private var selectedTraversal: PlaybackTraversal = .depthFirst

    private var isActivePlaylist: Bool {
        playback.activePlaylistName == node.name
            && queue.currentEntry != nil
    }

    private var isPlaying: Bool {
        playerState.playbackStatus == .playing
    }

    private var pinLimitReached: Bool {
        !node.isPinned && pinnedNodes.count >= PlaylistNode.maxPinned
    }

    var body: some View {
        let children = node.sortedChildren
        let tracks = node.sortedTracks

        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.s + 2) {
                playbackSection
                    .padding(.bottom, Theme.Spacing.s)

                if node.isSyncable {
                    syncStatus
                }

                if !children.isEmpty {
                    sectionTitle("Playlists")

                    ForEach(children) { child in
                        childRow(child)
                    }
                }

                if !tracks.isEmpty {
                    sectionTitle("Songs")
                        .padding(.top, Theme.Spacing.s)

                    ForEach(
                        Array(tracks.enumerated()),
                        id: \.element.id
                    ) { index, track in
                        TrackListRow(
                            track: track,
                            canMoveUp: index > 0,
                            canMoveDown: index < tracks.count - 1,
                            onPlay: {
                                play(startingAt: track)
                            }
                        )
                    }
                }

                if children.isEmpty && tracks.isEmpty {
                    ContentUnavailableView(
                        "Empty Playlist",
                        systemImage: "music.note",
                        description: Text("Add songs or create a nested playlist from the menu.")
                    )
                    .padding(.top, Theme.Spacing.l)
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.l)
        }
        .background { AppBackground() }
        .navigationTitle(node.name)
        .navigationBarTitleDisplayMode(.large)
        .task {
            if let playlistID = node.appleMusicPlaylistID {
                await ArtworkCache.shared.warm(playlistID: playlistID)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showPlaylistEditorSheet = true
                    } label: {
                        Label("New Playlist", systemImage: "plus")
                    }

                    Button {
                        showingRenameSheet = true
                    } label: {
                        Label("Rename Playlist", systemImage: "pencil")
                    }

                    Button {
                        showingAddSongsSheet = true
                    } label: {
                        Label("Add Songs", systemImage: "music.note")
                    }

                    Button {
                        togglePin()
                    } label: {
                        Label(
                            pinTitle,
                            systemImage: node.isPinned ? "pin.slash" : "pin"
                        )
                    }
                    .disabled(pinLimitReached)

                    if node.isSyncable {
                        Button {
                            Task { await syncWithAppleMusic() }
                        } label: {
                            Label(
                                "Sync with Apple Music",
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                        }
                        .disabled(isSyncing)
                    }

                    Divider()

                    Button {
                        previewQueue()
                    } label: {
                        Label("Preview Queue (Debug)", systemImage: "list.number")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showPlaylistEditorSheet) {
            PlaylistEditorSheet(parent: node)
        }
        .sheet(isPresented: $showingRenameSheet) {
            PlaylistEditorSheet(playlistToEdit: node)
        }
        .sheet(isPresented: $showingAddSongsSheet) {
            AddSongsSheet(playlist: node)
        }
        .alert(
            "Apple Music Sync",
            isPresented: Binding(
                get: { syncMessage != nil },
                set: { if !$0 { syncMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { syncMessage = nil }
        } message: {
            Text(syncMessage ?? "")
        }
    }

    // MARK: - Pinning

    private var pinTitle: String {
        if node.isPinned { return "Unpin from Home" }
        if pinLimitReached { return "Pin to Home (limit of \(PlaylistNode.maxPinned) reached)" }
        return "Pin to Home"
    }

    private func togglePin() {
        node.pinnedAt = node.isPinned ? nil : .now
        try? modelContext.save()
    }

    // MARK: - Section title

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .padding(.leading, Theme.Spacing.xs)
    }

    // MARK: - Sync

    private var syncStatus: some View {
        HStack(spacing: Theme.Spacing.s) {
            if isSyncing {
                ProgressView()
                    .controlSize(.small)
                Text("Syncing…")
            } else if let date = node.lastSyncedAt {
                Image(systemName: "checkmark.icloud")
                Text("Synced \(date.formatted(.relative(presentation: .named)))")
            } else {
                Image(systemName: "icloud")
                Text("Not synced yet")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.leading, Theme.Spacing.xs)
    }

    private func syncWithAppleMusic() async {
        guard !isSyncing else { return }

        isSyncing = true
        defer { isSyncing = false }

        do {
            let result = try await PlaylistImportService().sync(
                node,
                in: modelContext
            )

            if let id = node.appleMusicPlaylistID {
                ArtworkCache.shared.invalidate(playlistID: id)

                Task {
                    await ArtworkCache.shared.warm(playlistID: id)
                }
            }

            if result.hasChanges {
                syncMessage = "Added \(result.added), removed \(result.removed), "
                    + "updated \(result.updated). \(result.total) songs total."
            } else {
                syncMessage = "Already up to date."
            }
        } catch {
            syncMessage = error.localizedDescription
        }
    }

    // MARK: - Playback

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Button {
                if isActivePlaylist {
                    Task { await playback.togglePlayback() }
                } else {
                    play(startingAt: nil)
                }
            } label: {
                Label(
                    primaryTitle,
                    systemImage: primaryIcon
                )
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
            }
            .adaptiveGlassButton(prominent: true)
            .disabled(playback.isLoading)

            if let errorMessage = playback.errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            if playback.skippedTrackCount > 0 {
                Text(
                    "\(playback.skippedTrackCount) track(s) "
                    + "could not be included."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var primaryTitle: String {
        guard isActivePlaylist else { return "Play" }
        return isPlaying ? "Pause" : "Resume"
    }

    private var primaryIcon: String {
        guard isActivePlaylist, isPlaying else { return "play.fill" }
        return "pause.fill"
    }

    private func play(startingAt track: PlaylistTrack?) {
        let traversal = selectedTraversal

        Task {
            await playback.play(
                node: node,
                traversal: traversal,
                startingAt: track
            )
        }
    }

    // MARK: - Child playlist row

    private func childRow(_ child: PlaylistNode) -> some View {
        NavigationLink {
            PlaylistDetailView(node: child)
        } label: {
            GlassFolderRow(title: child.name)
        }
        .buttonStyle(.plain)
        .playlistDragAndDrop(for: child)
        .playlistActions(for: child)
    }

    // MARK: - Debug queue preview

    private func previewQueue() {
        let tracks = PlaylistTreeService.collectTracks(
            from: node,
            traversal: selectedTraversal
        )

        for (index, track) in tracks.enumerated() {
            print("\(index + 1). \(track.title)")
        }
    }
}
