import SwiftUI

struct GlassCard<Content: View>: View {
    var interactive = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(interactive: interactive)
    }
}
