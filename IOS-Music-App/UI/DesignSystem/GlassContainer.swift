import SwiftUI

struct GlassContainer<Content: View>: View {
    var spacing: CGFloat = Theme.Spacing.m
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}
