import SwiftUI
import SwiftData

struct PinPlaylistsSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \PlaylistNode.name)
    private var nodes: [PlaylistNode]

    @State private var search = ""

    private var pinnedCount: Int {
        nodes.filter(\.isPinned).count
    }

    private var filtered: [PlaylistNode] {
        search.isEmpty
            ? nodes
            : nodes.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(filtered) { node in
                        Button {
                            node.pinnedAt = node.isPinned ? nil : .now
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(node.name)

                                    if let parent = node.parent {
                                        Text("in \(parent.name)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                Image(systemName: node.isPinned ? "pin.fill" : "pin")
                                    .foregroundStyle(
                                        node.isPinned
                                            ? Color.accentColor
                                            : Color.secondary
                                    )
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(
                            !node.isPinned
                                && pinnedCount >= PlaylistNode.maxPinned
                        )
                    }
                } footer: {
                    Text("\(pinnedCount) of \(PlaylistNode.maxPinned) pinned")
                }
                .glassRows()
            }
            .glassListBackground()
            .navigationTitle("Pin Playlists")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .glassSheet()
    }
}
