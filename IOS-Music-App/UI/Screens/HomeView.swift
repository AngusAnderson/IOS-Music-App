import SwiftUI
import SwiftData
import MusicKit

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var playback: PlaybackService

    @AppStorage(ProfileKeys.name) private var name = "Your Name"

    @AppStorage(PlaybackTraversal.storageKey)
    private var selectedTraversal: PlaybackTraversal = .depthFirst

    @Query(sort: \PlayEvent.playedAt, order: .reverse)
    private var events: [PlayEvent]

    @Query(filter: #Predicate<PlaylistNode> { $0.pinnedAt != nil })
    private var pinnedNodes: [PlaylistNode]

    @State private var showingPinSheet = false

    // MARK: - Derived

    private var pinned: [PlaylistNode] {
        pinnedNodes.sorted {
            ($0.pinnedAt ?? .distantPast) < ($1.pinnedAt ?? .distantPast)
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)

        let base: String
        switch hour {
        case 5..<12: base = "Good morning"
        case 12..<18: base = "Good afternoon"
        default: base = "Good evening"
        }

        let first = name
            .split(separator: " ")
            .first
            .map(String.init)

        if let first, !first.isEmpty, name != "Your Name" {
            return "\(base), \(first)"
        }

        return base
    }

    private var recentDistinct: [PlayEvent] {
        var seen = Set<String>()
        var result: [PlayEvent] = []

        for event in events {
            let key = "\(event.title)|\(event.artistName)"

            if seen.insert(key).inserted {
                result.append(event)
            }

            if result.count == 10 { break }
        }

        return result
    }

    private var mostPlayed: [(event: PlayEvent, plays: Int)] {
        Dictionary(grouping: events) { "\($0.title)|\($0.artistName)" }
            .values
            .compactMap { group in
                group.first.map { (event: $0, plays: group.count) }
            }
            .sorted { $0.plays > $1.plays }
            .prefix(5)
            .map { $0 }
    }
    
    private var todayEvents: [PlayEvent] {
        events.filter { Calendar.current.isDateInToday($0.playedAt) }
    }

    private var todaySeconds: Double {
        todayEvents.reduce(0) { $0 + $1.effectiveListenSeconds }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    todayCard

                    if !recentDistinct.isEmpty {
                        jumpBackIn
                    }

                    pinnedSection

                    if !mostPlayed.isEmpty {
                        mostPlayedSection
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.l)
            }
            .background { AppBackground() }
            .navigationTitle(greeting)
            .navigationTitle(greeting)
            .navigationDestination(for: PlaylistNode.self) { node in
                PlaylistDetailView(node: node)
            }
            .sheet(isPresented: $showingPinSheet) {
                PinPlaylistsSheet()
            }
            .sheet(isPresented: $showingPinSheet) {
                PinPlaylistsSheet()
            }
        }
    }

    // MARK: - Sections

    private var jumpBackIn: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + 2) {
            sectionTitle("Jump back in")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    ForEach(recentDistinct) { event in
                        RecentSongCard(event: event) {
                            play(event)
                        }
                    }
                }
            }
        }
    }

    private var pinnedSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + 2) {
            HStack {
                sectionTitle("Pinned")

                Spacer()

                Button(pinned.isEmpty ? "Add" : "Edit") {
                    showingPinSheet = true
                }
                .font(.subheadline)
            }

            if pinned.isEmpty {
                Button {
                    showingPinSheet = true
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "pin")
                            .font(.title2)

                        Text("Pin up to \(PlaylistNode.maxPinned) playlists")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.l)
                    .background(
                        .thinMaterial,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: Theme.Spacing.s + 4),
                        GridItem(.flexible())
                    ],
                    spacing: Theme.Spacing.s + 4
                ) {
                    ForEach(pinned) { node in
                        NavigationLink(value: node) {
                            PinnedCard(node: node)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Unpin", systemImage: "pin.slash") {
                                node.pinnedAt = nil
                            }
                        }
                    }
                }
            }
        }
    }

    private var mostPlayedSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            sectionTitle("Most played")

            ForEach(mostPlayed, id: \.event.id) { item in
                HStack(spacing: Theme.Spacing.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.event.title).lineLimit(1)

                        Text(item.event.artistName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text("\(item.plays) plays")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, Theme.Spacing.s)
                .contentShape(Rectangle())
                .onTapGesture { play(item.event) }
                .overlay(alignment: .bottom) {
                    Divider().opacity(0.3)
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.title3.weight(.semibold))
    }
    
    private var todayCard: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: "headphones")
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("Listened today")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(formattedListening(todaySeconds))
                    .font(.title2.weight(.semibold))
                    .contentTransition(.numericText())
            }

            Spacer()

            Text("\(todayEvents.count) songs")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            .thinMaterial,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    private func formattedListening(_ seconds: Double) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60

        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m" }
        return "\(total)s"
    }

    // MARK: - Playback

    private func play(_ event: PlayEvent) {
        guard
            let track = localTrack(for: event, in: modelContext),
            let playlist = track.playlist
        else {
            return
        }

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

// MARK: - Local track lookup

@MainActor
func localTrack(for event: PlayEvent, in context: ModelContext) -> PlaylistTrack? {
    let title = event.title
    let artist = event.artistName

    var descriptor = FetchDescriptor<PlaylistTrack>(
        predicate: #Predicate {
            $0.title == title && $0.artistName == artist
        }
    )
    descriptor.fetchLimit = 1

    return try? context.fetch(descriptor).first
}

// MARK: - Pinned card

private struct PinnedCard: View {
    let node: PlaylistNode

    var body: some View {
        HStack(spacing: Theme.Spacing.s + 2) {
            Image(systemName: "music.note.list")
                .font(.title3)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(node.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text("\(node.tracks.count) songs")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.s + 2)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(
            .thinMaterial,
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }
}

// MARK: - Recent song card

private struct RecentSongCard: View {
    let event: PlayEvent
    let onPlay: () -> Void

    @Environment(\.modelContext) private var modelContext
    @ObservedObject private var artworkCache = ArtworkCache.shared

    @State private var track: PlaylistTrack?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            cover

            Text(event.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)

            Text(event.artistName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 140, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .task {
            track = localTrack(for: event, in: modelContext)

            guard let track else { return }

            if let id = track.playlist?.appleMusicPlaylistID {
                await artworkCache.warm(playlistID: id)
            }

            artworkCache.request(for: track)
        }
    }

    @ViewBuilder
    private var cover: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        if let track, let artwork = artworkCache.artwork(for: track) {
            ArtworkImage(artwork, width: 140, height: 140)
                .clipShape(shape)
        } else {
            Image(systemName: "music.note")
                .font(.title)
                .foregroundStyle(.secondary)
                .frame(width: 140, height: 140)
                .background(.thinMaterial, in: shape)
        }
    }
}
