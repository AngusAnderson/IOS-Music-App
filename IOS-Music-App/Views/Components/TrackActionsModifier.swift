import SwiftUI
import SwiftData

private struct TrackActionsModifier: ViewModifier {
    @Environment(\.modelContext) private var modelContext

    let track: PlaylistTrack
    let canMoveUp: Bool
    let canMoveDown: Bool

    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button {
                    reorder(.up)
                } label: {
                    Label("Move Up", systemImage: "arrow.up")
                }
                .disabled(!canMoveUp)

                Button {
                    reorder(.down)
                } label: {
                    Label("Move Down", systemImage: "arrow.down")
                }
                .disabled(!canMoveDown)
            }
            .alert(
                "Could Not Reorder Song",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private func reorder(_ direction: ReorderDirection) {
        do {
            try withAnimation {
                try TrackEditingService.reorder(
                    track,
                    direction: direction,
                    in: modelContext
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension View {
    func trackActions(
        for track: PlaylistTrack,
        canMoveUp: Bool,
        canMoveDown: Bool
    ) -> some View {
        modifier(
            TrackActionsModifier(
                track: track,
                canMoveUp: canMoveUp,
                canMoveDown: canMoveDown
            )
        )
    }
}
