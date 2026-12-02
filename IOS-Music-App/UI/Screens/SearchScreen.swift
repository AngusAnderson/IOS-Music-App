import SwiftUI
import SwiftData
import MusicKit

struct SearchScreen: View {
    @State private var searchText = ""

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            SearchResultsView(query: trimmedQuery)
                .navigationTitle("Search")
                .searchable(
                    text: $searchText,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Playlists and songs"
                )
        }
    }
}

// MARK: - Results

struct SearchResultsView: View {
    let query: String

    @Query private var nodes: [PlaylistNode]
    @Query private var tracks: [PlaylistTrack]

    @EnvironmentObject private var playback: PlaybackService

    @AppStorage(PlaybackTraversal.storageKey)
    private var selectedTraversal: PlaybackTraversal = .depthFirst

    init(query: String) {
        self.query = query

        var nodeDescriptor: FetchDescriptor<PlaylistNode>
        var trackDescriptor: FetchDescriptor<PlaylistTrack>

        if query.isEmpty {
            nodeDescriptor = FetchDescriptor(
                predicate: #Predicate { _ in false }
            )
            trackDescriptor = FetchDescriptor(
                predicate: #Predicate { _ in false }
            )
        } else {
            let q = query

            nodeDescriptor = FetchDescriptor(
                predicate: #Predicate { $0.name.localizedStandardContains(q) },
                sortBy: [SortDescriptor(\.name)]
            )

            trackDescriptor = FetchDescriptor(
                predicate: #Predicate {
                    $0.title.localizedStandardContains(q)
                        || $0.artistName.localizedStandardContains(q)
                },
                sortBy: [SortDescriptor(\.title)]
            )
        }

        nodeDescriptor.fetchLimit = 30
        trackDescriptor.fetchLimit = 60

        _nodes = Query(nodeDescriptor)
        _tracks = Query(trackDescriptor)
    }

    var body: some View {
        ScrollView {
            if query.isEmpty {
                ContentUnavailableView(
                    "Search Your Library",
                    systemImage: "magnifyingglass",
                    description: Text("Find playlists and songs by name or artist.")
                )
                .padding(.top, 80)
            } else if nodes.isEmpty && tracks.isEmpty {
                ContentUnavailableView.search(text: query)
                    .padding(.top, 80)
            } else {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.s + 2) {
                    if !nodes.isEmpty {
                        sectionTitle("Playlists")

                        ForEach(nodes) { node in
                            NavigationLink {
                                PlaylistDetailView(node: node)
                            } label: {
                                GlassFolderRow(title: node.name)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !tracks.isEmpty {
                        sectionTitle("Songs")
                            .padding(.top, Theme.Spacing.s)

                        ForEach(tracks) { track in
                            SearchSongRow(track: track) {
                                play(track)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.l)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background { AppBackground() }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .padding(.leading, Theme.Spacing.xs)
    }

    private func play(_ track: PlaylistTrack) {
        guard let playlist = track.playlist else { return }

        let traversal = selectedTraversal

        Task {
            await playback.play(
                node: playlist,
                traversal: traversal,
                startingAt: track
            )
        }
    }
}

// MARK: - Song row

private struct SearchSongRow: View {
    let track: PlaylistTrack
    let onPlay: () -> Void

    @ObservedObject private var artworkCache = ArtworkCache.shared

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            cover

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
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
        .accessibilityHint("Plays this song")
        .task {
            if let id = track.playlist?.appleMusicPlaylistID {
                await artworkCache.warm(playlistID: id)
            }

            artworkCache.request(for: track)
        }
    }

    private var subtitle: String {
        if let playlist = track.playlist {
            return "\(track.artistName) · \(playlist.name)"
        }

        return track.artistName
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
}

extension View {
    @ViewBuilder
    func searchField(text: Binding<String>, prompt: String) -> some View {
        if #available(iOS 26, *) {
            searchable(text: text, prompt: prompt)
        } else {
            searchable(
                text: text,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: prompt
            )
        }
    }

    @ViewBuilder
    func activateSearchOnSelection() -> some View {
        if #available(iOS 26, *) {
            tabViewSearchActivation(.searchTabSelection)
        } else {
            self
        }
    }
}
