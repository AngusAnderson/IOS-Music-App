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
    @State private var showingSplitConfirm = false
    @State private var showingAlbumSplitConfirm = false
    @State private var splitMessage: String?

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

    // MARK: - Body

    var body: some View {
        // Uncomment to debug re-render loops:
        // let _ = Self._printChanges()

        let pinnedChildren = node.pinnedChildren
        let otherChildren = node.unpinnedChildren
        let tracks = node.sortedTracks
        let hasChildren = !pinnedChildren.isEmpty || !otherChildren.isEmpty

        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.s + 2) {
                playbackSection
                    .padding(.bottom, Theme.Spacing.s)

                if node.isSyncable {
                    syncStatus
                }

                if !pinnedChildren.isEmpty {
                    pinnedSectionTitle

                    ForEach(pinnedChildren) { child in
                        childRow(child)
                    }
                }

                if !otherChildren.isEmpty {
                    sectionTitle("Playlists")
                        .padding(
                            .top,
                            pinnedChildren.isEmpty ? 0 : Theme.Spacing.s
                        )

                    ForEach(otherChildren) { child in
                        childRow(child)
                    }
                }

                if !tracks.isEmpty {
                    songsSection(tracks)
                }

                if !hasChildren && tracks.isEmpty {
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
            .animation(.default, value: pinnedChildren.map(\.id))
        }
        .background { AppBackground() }
        .navigationTitle(node.name)
        .navigationBarTitleDisplayMode(.large)
        .overlay(alignment: .bottom) { toastOverlay }
        .task {
            if let playlistID = node.appleMusicPlaylistID {
                await ArtworkCache.shared.warm(playlistID: playlistID)
            }
        }
        .toolbar { toolbarContent }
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
        .confirmationDialog(
            "Split into artist playlists?",
            isPresented: $showingSplitConfirm,
            titleVisibility: .visible
        ) {
            Button("Split by Artist") { splitByArtist() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Songs will move into a new playlist for each artist inside this playlist.")
        }
        .confirmationDialog(
            "Split into album playlists?",
            isPresented: $showingAlbumSplitConfirm,
            titleVisibility: .visible
        ) {
            Button("Split by Album") {
                Task { await splitByAlbum() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Songs will move into a new playlist for each album inside this playlist.")
        }
        .alert(
            "Split Playlist",
            isPresented: Binding(
                get: { splitMessage != nil },
                set: { if !$0 { splitMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { splitMessage = nil }
        } message: {
            Text(splitMessage ?? "")
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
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

                if PlaylistSplitService.hasSingleArtist(node) {
                    Button {
                        showingAlbumSplitConfirm = true
                    } label: {
                        Label(
                            "Split into Album Playlists",
                            systemImage: "square.stack"
                        )
                    }
                } else {
                    Button {
                        showingSplitConfirm = true
                    } label: {
                        Label(
                            "Split into Artist Playlists",
                            systemImage: "person.2.crop.square.stack"
                        )
                    }
                    .disabled(node.tracks.isEmpty)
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

                Button {
                    dumpTree()
                } label: {
                    Label("Dump Tree (Debug)", systemImage: "ladybug")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    // MARK: - Songs section

    @ViewBuilder
    private func songsSection(_ tracks: [PlaylistTrack]) -> some View {
        sectionTitle("Songs")
            .padding(.top, Theme.Spacing.s)

        ForEach(indexedTracks(tracks), id: \.track.id) { item in
            songRow(item, total: tracks.count)
        }
    }

    private func indexedTracks(
        _ tracks: [PlaylistTrack]
    ) -> [(index: Int, track: PlaylistTrack)] {
        tracks.enumerated().map { (index: $0.offset, track: $0.element) }
    }

    private func songRow(
        _ item: (index: Int, track: PlaylistTrack),
        total: Int
    ) -> some View {
        TrackListRow(
            track: item.track,
            canMoveUp: item.index > 0,
            canMoveDown: item.index < total - 1,
            onPlay: { play(startingAt: item.track) }
        )
    }

    // MARK: - Toast

    @ViewBuilder
    private var toastOverlay: some View {
        if let message = playback.toastMessage {
            Text(message)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.bottom, Theme.Spacing.l)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - Pinning (Home)

    private var pinTitle: String {
        if node.isPinned { return "Unpin from Home" }
        if pinLimitReached { return "Pin to Home (limit of \(PlaylistNode.maxPinned) reached)" }
        return "Pin to Home"
    }

    private func togglePin() {
        node.pinnedAt = node.isPinned ? nil : .now
        try? modelContext.save()
    }

    // MARK: - Splitting

    private func splitByArtist() {
        do {
            let result = try PlaylistSplitService.splitByArtist(
                node,
                in: modelContext
            )

            Haptics.queued()
            splitMessage = "Moved \(result.songsMoved) songs into "
                + "\(result.playlistsCreated) new playlist(s)"
                + (result.playlistsReused > 0
                   ? " and \(result.playlistsReused) existing one(s)."
                   : ".")
        } catch {
            splitMessage = error.localizedDescription
        }
    }

    private func splitByAlbum() async {
        do {
            let result = try await PlaylistSplitService.splitByAlbum(
                node,
                in: modelContext
            )

            Haptics.queued()
            splitMessage = "Moved \(result.songsMoved) songs into "
                + "\(result.playlistsCreated) new album playlist(s)"
                + (result.playlistsReused > 0
                   ? " and \(result.playlistsReused) existing one(s)."
                   : ".")
        } catch {
            splitMessage = error.localizedDescription
        }
    }

    // MARK: - Section titles

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .padding(.leading, Theme.Spacing.xs)
    }

    private var pinnedSectionTitle: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "pin.fill")
                .font(.subheadline)
                .foregroundStyle(Theme.accent)

            Text("Pinned")
                .font(.title3.weight(.semibold))
        }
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
        NavigationLink(value: child) {
            GlassFolderRow(title: child.name)
        }
        .buttonStyle(.plain)
        .playlistDragAndDrop(for: child)
        .playlistActions(for: child)
    }

    // MARK: - Debug

    private func previewQueue() {
        let tracks = PlaylistTreeService.collectTracks(
            from: node,
            traversal: selectedTraversal
        )

        for (index, track) in tracks.enumerated() {
            print("\(index + 1). \(track.title)")
        }
    }

    private func dumpTree() {
        let all = (try? modelContext.fetch(FetchDescriptor<PlaylistNode>())) ?? []

        for n in all.sorted(by: { $0.name < $1.name }) {
            var chain: [String] = []
            var seen = Set<UUID>()
            var cur: PlaylistNode? = n

            while let c = cur, seen.insert(c.id).inserted {
                chain.append(c.name)
                cur = c.parent
            }

            print(
                "\(n.name) | id \(n.id.uuidString.prefix(4))",
                "| parent:", n.parent?.name ?? "nil",
                "| children:", n.children.map(\.name),
                "| tracks:", n.tracks.count,
                "| path:", chain.reversed().joined(separator: " > "),
                cur != nil ? "| ⚠️ CYCLE" : ""
            )
        }
    }
}
