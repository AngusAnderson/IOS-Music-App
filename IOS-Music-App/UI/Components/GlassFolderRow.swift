import SwiftUI

struct GlassFolderRow: View {
    let title: String

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: "folder.fill")
                .foregroundStyle(Theme.accent)

            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(
            in: RoundedRectangle(
                cornerRadius: Theme.Radius.row,
                style: .continuous
            ),
            interactive: true
        )
        .contentShape(Rectangle())
    }
}
