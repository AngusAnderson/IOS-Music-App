import SwiftUI

@available(iOS 26, *)
private func makeGlass(tint: Color?, interactive: Bool) -> Glass {
    var value = Glass.regular
    if let tint { value = value.tint(tint) }
    if interactive { value = value.interactive() }
    return value
}

extension View {
    @ViewBuilder
    func glassSurface<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        let erased = AnyShape(shape)

        if #available(iOS 26, *) {
            self.glassEffect(
                makeGlass(tint: tint, interactive: interactive),
                in: erased
            )
        } else {
            self
                .background(.ultraThinMaterial, in: erased)
                .overlay(erased.stroke(.white.opacity(0.15), lineWidth: 0.5))
        }
    }

    func glassCard(interactive: Bool = false) -> some View {
        glassSurface(
            in: RoundedRectangle(
                cornerRadius: Theme.Radius.card,
                style: .continuous
            ),
            interactive: interactive
        )
    }
}
