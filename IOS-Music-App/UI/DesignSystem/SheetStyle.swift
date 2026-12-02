import SwiftUI

extension View {
    func glassListBackground() -> some View {
        scrollContentBackground(.hidden)
    }

    func glassSheet() -> some View {
        presentationBackground { AppBackground() }
    }

    func glassRows() -> some View {
        listRowBackground(Rectangle().fill(.thinMaterial))
    }

    func glassCapsuleButton(tint: Color? = nil) -> some View {
        self
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s - 1)
            .glassSurface(in: Capsule(), tint: tint, interactive: true)
    }
}
