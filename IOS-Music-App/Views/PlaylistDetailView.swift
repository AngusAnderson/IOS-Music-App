import SwiftUI

struct PlaylistDetailView: View {
    let node: PlaylistNode

    @State private var showPlaylistEditorSheet = false
    @State private var showingRenameSheet = false
    @State private var showingAddSongsSheet = false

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
