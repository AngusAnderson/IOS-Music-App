import SwiftUI
import SwiftData

struct PlaylistDetailView: View {
    let node: PlaylistNode

    @Environment(\.modelContext) private var modelContext

    @State private var showPlaylistEditorSheet = false
    @State private var showingRenameSheet = false
    @State private var showingAddSongsSheet = false
    @State private var isSyncing = false
    @State private var syncMessage: String?

    @EnvironmentObject private var playback: PlaybackService

    @AppStorage(PlaybackTraversal.storageKey)
    private var selectedTraversal: PlaybackTraversal = .depthFirst

    var body: some View {
        let children = node.sortedChildren
        let tracks = node.sortedTracks

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Button("Preview Queue") {
                    previewQueue()
                }
                .buttonStyle(.bordered)

                playbackSection
                    .padding(.bottom, 12)

                if node.isSyncable {
                    syncStatus
                }

                if !children.isEmpty {
                    Text("Playlists")
                        .font(.headline)

                    ForEach(children) { child in
                        childRow(child)
                    }
                }

                if !tracks.isEmpty {
                    Text("Songs")
                        .font(.headline)
                        .padding(.top, 12)

                    ForEach(
                        Array(tracks.enumerated()),
                        id: \.element.id
                    ) { index, track in
                        TrackListRow(
                            track: track,
                            canMoveUp: index > 0,
                            canMoveDown: index < tracks.count - 1
                        )
                    }
                }
            }
            .padding()
        }
        .navigationTitle(node.name)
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

    // MARK: - Sync

    private var syncStatus: some View {
        HStack(spacing: 8) {
            if isSyncing {
                ProgressView()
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
        VStack(alignment: .leading, spacing: 12) {
            Text("Playback")
                .font(.headline)

            Button {
                let traversal = selectedTraversal

                Task {
                    await playback.play(
                        node: node,
                        traversal: traversal
                    )
                }
            } label: {
                Label(
                    "Play This Playlist",
                    systemImage: "play.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(playback.isLoading)

            HStack {
                Button {
                    playback.pause()
                } label: {
                    Label("Pause", systemImage: "pause.fill")
                }

                Spacer()

                Button {
                    Task {
                        await playback.resume()
                    }
                } label: {
                    Label("Resume", systemImage: "play.fill")
                }
            }
            .buttonStyle(.bordered)
            .disabled(playback.isLoading)

            if playback.isLoading {
                ProgressView("Preparing Playback…")
            }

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

    // MARK: - Child playlist row

    private func childRow(_ child: PlaylistNode) -> some View {
        NavigationLink {
            PlaylistDetailView(node: child)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(.tint)

                Text(child.name)
                    .foregroundStyle(.primary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.secondary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .contentShape(Rectangle())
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
