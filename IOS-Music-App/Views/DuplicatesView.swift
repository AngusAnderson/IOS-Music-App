import SwiftUI
import SwiftData

struct DuplicateGroup: Identifiable {
    let id: String
    let title: String
    let artist: String
    let tracks: [PlaylistTrack]
}

private struct TrackSnapshot {
    let title: String
    let artistName: String
    let albumTitle: String?
    let sortIndex: Int
    let musicItemID: String?
    let sourceRawValue: String
    let isFromAppleMusic: Bool
    let playlist: PlaylistNode?

    init(_ track: PlaylistTrack) {
        title = track.title
        artistName = track.artistName
        albumTitle = track.albumTitle
        sortIndex = track.sortIndex
        musicItemID = track.musicItemID
        sourceRawValue = track.sourceRawValue
        isFromAppleMusic = track.isFromAppleMusic
        playlist = track.playlist
    }
}

enum DuplicateFinder {
    static func groups(from tracks: [PlaylistTrack]) -> [DuplicateGroup] {
        let withIDs = tracks.filter { !($0.musicItemID ?? "").isEmpty }
        let grouped = Dictionary(grouping: withIDs) { $0.musicItemID ?? "" }

        return grouped.compactMap { id, items -> DuplicateGroup? in
            guard items.count > 1, let first = items.first else { return nil }

            let ordered = items.sorted {
                let a = $0.playlist?.name ?? ""
                let b = $1.playlist?.name ?? ""
                return a == b ? $0.sortIndex < $1.sortIndex : a < b
            }

            return DuplicateGroup(
                id: id,
                title: first.title,
                artist: first.artistName,
                tracks: ordered
            )
        }
        .sorted { $0.title.lowercased() < $1.title.lowercased() }
    }
}

struct DuplicatesView: View {
    @Environment(\.modelContext) private var context

    @Query private var allTracks: [PlaylistTrack]
    @Query(sort: \PlaylistNode.name) private var nodes: [PlaylistNode]

    @State private var selection = Set<UUID>()
    @State private var showingMovePicker = false
    @State private var undoLabel: String?
    @State private var undoAction: (() -> Void)?

    private var groups: [DuplicateGroup] {
        DuplicateFinder.groups(from: allTracks)
    }

    var body: some View {
        Group {
            if groups.isEmpty {
                ContentUnavailableView(
                    "No Duplicates",
                    systemImage: "checkmark.circle",
                    description: Text("Every song appears only once.")
                )
            } else {
                list
            }
        }
        .navigationTitle("Duplicates")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Select repeats in the same playlist") {
                        selectSamePlaylistRepeats()
                    }

                    Button("Select all extra copies") {
                        selectExtraCopies()
                    }

                    Button("Clear selection") {
                        selection.removeAll()
                    }
                } label: {
                    Image(systemName: "checklist")
                }
                .disabled(groups.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $showingMovePicker) { movePicker }
    }

    // MARK: - List

    private var list: some View {
        List(selection: $selection) {
            ForEach(groups) { group in
                Section {
                    ForEach(group.tracks) { track in
                        row(track).tag(track.id)
                    }
                } header: {
                    Text("\(group.title) · \(group.artist)")
                }
            }
        }
        .environment(\.editMode, .constant(.active))
    }

    private func row(_ track: PlaylistTrack) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(path(for: track.playlist))
                .lineLimit(1)

            if track.playlist?.isSyncable == true {
                Text("In a synced playlist, so it returns on the next sync")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func path(for node: PlaylistNode?) -> String {
        var names: [String] = []
        var current = node
        var guardCount = 0

        while let item = current, guardCount < 20 {
            names.append(item.name)
            current = item.parent
            guardCount += 1
        }

        return names.isEmpty ? "No playlist" : names.reversed().joined(separator: " › ")
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: Theme.Spacing.s) {
            if let undoLabel {
                HStack {
                    Text(undoLabel)
                        .font(.footnote)

                    Spacer()

                    Button("Undo") { performUndo() }
                        .font(.footnote.weight(.semibold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if !selection.isEmpty {
                HStack(spacing: Theme.Spacing.m) {
                    Button(role: .destructive) {
                        deleteSelected()
                    } label: {
                        Label("Delete (\(selection.count))", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)

                    Button {
                        showingMovePicker = true
                    } label: {
                        Label("Move (\(selection.count))", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s)
                .background(.bar)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
    }

    // MARK: - Move picker

    private var movePicker: some View {
        NavigationStack {
            List(nodes) { node in
                Button(path(for: node)) {
                    moveSelected(to: node)
                    showingMovePicker = false
                }
            }
            .navigationTitle("Move to…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingMovePicker = false }
                }
            }
        }
    }

    // MARK: - Selection helpers

    private func selectSamePlaylistRepeats() {
        var ids = Set<UUID>()

        for group in groups {
            var seen = Set<UUID>()

            for track in group.tracks {
                guard let playlistID = track.playlist?.id else { continue }

                if !seen.insert(playlistID).inserted {
                    ids.insert(track.id)
                }
            }
        }

        selection = ids
    }

    private func selectExtraCopies() {
        var ids = Set<UUID>()

        for group in groups {
            for track in group.tracks.dropFirst() {
                ids.insert(track.id)
            }
        }

        selection = ids
    }

    // MARK: - Actions

    private func deleteSelected() {
        var victims = allTracks.filter { selection.contains($0.id) }

        // Never delete the last remaining copy of a song.
        for group in groups {
            let chosen = group.tracks.filter { selection.contains($0.id) }

            if chosen.count == group.tracks.count, let keep = chosen.first {
                victims.removeAll { $0.id == keep.id }
            }
        }

        guard !victims.isEmpty else {
            selection.removeAll()
            return
        }

        let snapshots = victims.map(TrackSnapshot.init)

        for track in victims {
            context.delete(track)
        }

        try? context.save()

        selection.removeAll()
        Haptics.queued()

        registerUndo(label: "Deleted \(snapshots.count) song(s)") {
            for snap in snapshots {
                let track = PlaylistTrack(
                    title: snap.title,
                    artistName: snap.artistName,
                    sortIndex: snap.sortIndex,
                    musicItemID: snap.musicItemID,
                    source: MusicReferenceSource(rawValue: snap.sourceRawValue) ?? .library,
                    isFromAppleMusic: snap.isFromAppleMusic,
                    albumTitle: snap.albumTitle
                )

                context.insert(track)
                track.playlist = snap.playlist
            }

            try? context.save()
        }
    }

    private func moveSelected(to destination: PlaylistNode) {
        let moving = allTracks.filter { selection.contains($0.id) }
        guard !moving.isEmpty else { return }

        let records = moving.map {
            (track: $0, from: $0.playlist, sortIndex: $0.sortIndex)
        }

        var next = (destination.tracks.map(\.sortIndex).max() ?? -1) + 1

        for track in moving {
            track.playlist = destination
            track.sortIndex = next
            next += 1
        }

        try? context.save()

        selection.removeAll()
        Haptics.queued()

        registerUndo(label: "Moved \(records.count) song(s)") {
            for record in records {
                record.track.playlist = record.from
                record.track.sortIndex = record.sortIndex
            }

            try? context.save()
        }
    }

    private func registerUndo(label: String, action: @escaping () -> Void) {
        withAnimation {
            undoLabel = label
            undoAction = action
        }

        Task {
            try? await Task.sleep(for: .seconds(8))

            if undoLabel == label {
                withAnimation {
                    undoLabel = nil
                    undoAction = nil
                }
            }
        }
    }

    private func performUndo() {
        undoAction?()

        withAnimation {
            undoLabel = nil
            undoAction = nil
        }

        Haptics.toggle(isOn: false)
    }
}
