import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @AppStorage(PlaybackTraversal.storageKey)
    private var selectedTraversal: PlaybackTraversal = .depthFirst

    @AppStorage(ShuffleStyle.storageKey)
    private var shuffleStyle: ShuffleStyle = .standard

    @AppStorage(AppSettings.dynamicBackgroundKey)
    private var dynamicBackground = true

    @Query(
        filter: #Predicate<PlaylistNode> { $0.appleMusicPlaylistID != nil }
    )
    private var syncablePlaylists: [PlaylistNode]

    @State private var isSyncing = false
    @State private var syncProgress: (done: Int, total: Int) = (0, 0)
    @State private var syncMessage: String?

    private var lastSynced: Date? {
        syncablePlaylists.compactMap(\.lastSyncedAt).max()
    }

    var showsDone = true

    var body: some View {
        NavigationStack {
            Form {
                // MARK: Playback order
                Section {
                    Picker(
                        "Traversal",
                        selection: $selectedTraversal
                    ) {
                        ForEach(
                            PlaybackTraversal.allCases,
                            id: \.self
                        ) { traversal in
                            Text(traversal.title)
                                .tag(traversal)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Playback Order")
                } footer: {
                    Text(
                        selectedTraversal.explanation
                        + "\n\nChanges apply when you start a new playlist. "
                        + "The current queue is not changed."
                    )
                }
                .listRowBackground(rowBackground)

                // MARK: Shuffle
                Section {
                    Picker(
                        "Folder shuffle",
                        selection: $shuffleStyle
                    ) {
                        ForEach(ShuffleStyle.allCases) { style in
                            Text(style.title)
                                .tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Shuffle")
                } footer: {
                    Text(shuffleFooter)
                }
                .listRowBackground(rowBackground)

                // MARK: Appearance
                Section {
                    Toggle(
                        "Match Album Colours",
                        isOn: $dynamicBackground
                    )
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("Tints the app background with colours from the song that's playing.")
                }
                .glassRows()

                // MARK: Apple Music
                Section {
                    Button {
                        Task { await syncEverything() }
                    } label: {
                        HStack {
                            Label(
                                "Sync All with Apple Music",
                                systemImage: "arrow.triangle.2.circlepath"
                            )

                            Spacer()

                            if isSyncing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSyncing || syncablePlaylists.isEmpty)

                    if isSyncing, syncProgress.total > 0 {
                        ProgressView(
                            value: Double(syncProgress.done),
                            total: Double(syncProgress.total)
                        )
                    }
                } header: {
                    Text("Apple Music")
                } footer: {
                    Text(syncFooter)
                }
                .listRowBackground(rowBackground)

                // MARK: Library tools
                Section {
                    NavigationLink {
                        DuplicatesView()
                    } label: {
                        Label(
                            "Find Duplicates",
                            systemImage: "square.on.square"
                        )
                    }
                } header: {
                    Text("Library")
                } footer: {
                    Text("Find songs that appear more than once, then delete or move them in bulk. You can undo afterwards.")
                }
                .listRowBackground(rowBackground)
            }
            .scrollContentBackground(.hidden)
            .background { if !showsDone { AppBackground() } }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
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
        .glassSheet()
    }

    private var rowBackground: some View {
        Rectangle().fill(.thinMaterial)
    }

    private var shuffleFooter: String {
        switch shuffleStyle {
        case .standard:
            return "Shuffles every song in the playlist and its folders together."
        case .balanced:
            return "Gives every sub-playlist an equal chance, so a small folder isn't drowned out by a big one. Applies when you start a playlist that has folders with shuffle on."
        }
    }

    private var syncFooter: String {
        if syncablePlaylists.isEmpty {
            return "No imported playlists to sync yet."
        }

        var text = "\(syncablePlaylists.count) imported playlist(s)."

        if let lastSynced {
            text += " Last synced "
                + lastSynced.formatted(.relative(presentation: .named)) + "."
        }

        return text
    }

    private func syncEverything() async {
        guard !isSyncing else { return }

        isSyncing = true
        syncProgress = (0, 0)
        defer { isSyncing = false }

        do {
            let result = try await PlaylistImportService().syncAll(
                in: modelContext
            ) { done, total in
                syncProgress = (done, total)
            }

            var lines: [String] = []

            if result.hasChanges {
                lines.append(
                    "Synced \(result.playlistsSynced) playlist(s): "
                    + "\(result.added) added, \(result.removed) removed, "
                    + "\(result.updated) updated."
                )
            } else {
                lines.append("Everything is already up to date.")
            }

            if !result.failures.isEmpty {
                lines.append("\nCouldn't sync:")
                lines.append(contentsOf: result.failures)
            }

            syncMessage = lines.joined(separator: "\n")
        } catch {
            syncMessage = error.localizedDescription
        }
    }
}
