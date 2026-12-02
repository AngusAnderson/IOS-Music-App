import SwiftUI
import SwiftData

struct LibraryView: View {
    @Query(
        filter: #Predicate<PlaylistNode> { node in
            node.parent == nil
        },
        sort: \PlaylistNode.sortIndex
    )
    private var rootNodes: [PlaylistNode]

    @State private var showingSettings = false
    @State private var showingImportSheet = false

    var body: some View {
        NavigationStack {
            Group {
                if rootNodes.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(spacing: Theme.Spacing.s + 2) {
                            ForEach(rootNodes) { node in
                                NavigationLink {
                                    PlaylistDetailView(node: node)
                                } label: {
                                    GlassFolderRow(title: node.name)
                                }
                                .buttonStyle(.plain)
                                .playlistDragAndDrop(for: node)
                                .playlistActions(for: node)
                            }
                        }
                        .padding(.horizontal, Theme.Spacing.m)
                        .padding(.top, Theme.Spacing.s)
                        .padding(.bottom, Theme.Spacing.l)
                    }
                }
            }
            .background { AppBackground() }
            .navigationTitle("Your library")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingImportSheet = true
                    } label: {
                        Label(
                            "Import Playlists",
                            systemImage: "square.and.arrow.down"
                        )
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NowPlayingBar()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showingImportSheet) {
            ImportPlaylistsSheet()
        }
        .albumTint()
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Playlists Yet", systemImage: "music.note.list")
        } description: {
            Text("Import your Apple Music playlists to get started.")
        } actions: {
            Button("Import Playlists") {
                showingImportSheet = true
            }
            .adaptiveGlassButton(prominent: true)
        }
    }
}
