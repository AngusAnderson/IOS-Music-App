import SwiftUI

struct TrackListRow: View {
    let track: PlaylistTrack
    let canMoveUp: Bool
    let canMoveDown: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text(track.title)
                    .font(.body)
                Text(track.artistName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.secondary.opacity(0.05),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .contentShape(Rectangle())
        .trackActions(
            for: track,
            canMoveUp: canMoveUp,
            canMoveDown: canMoveDown
        )
    }
}
