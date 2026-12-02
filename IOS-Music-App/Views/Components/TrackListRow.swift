import SwiftUI

struct TrackListRow: View {
    let track: PlaylistTrack
    let canMoveUp: Bool
    let canMoveDown: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: "music.note")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(.thinMaterial, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body)
                    .lineLimit(1)

                Text(track.artistName)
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
        .trackActions(
            for: track,
            canMoveUp: canMoveUp,
            canMoveDown: canMoveDown
        )
    }
}
