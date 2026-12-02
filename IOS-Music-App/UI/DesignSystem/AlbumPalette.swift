import SwiftUI
import MusicKit
import UIKit

// MARK: - Environment

private struct AlbumAccentKey: EnvironmentKey {
    static let defaultValue: Color = Theme.accent
}

extension EnvironmentValues {
    var albumAccent: Color {
        get { self[AlbumAccentKey.self] }
        set { self[AlbumAccentKey.self] = newValue }
    }
}

// MARK: - Palette

struct AlbumPalette: Equatable {
    var base: Color
    var accentA: Color
    var accentB: Color

    static let standard = AlbumPalette(
        base: Theme.accent,
        accentA: Theme.accent,
        accentB: .pink
    )

    init(base: Color, accentA: Color, accentB: Color) {
        self.base = base
        self.accentA = accentA
        self.accentB = accentB
    }

    init?(artwork: Artwork) {
        guard let background = artwork.backgroundColor else { return nil }

        let base = Color(cgColor: background)

        self.base = base
        self.accentA = artwork.secondaryTextColor.map { Color(cgColor: $0) } ?? base
        self.accentB = artwork.tertiaryTextColor.map { Color(cgColor: $0) }
            ?? artwork.primaryTextColor.map { Color(cgColor: $0) }
            ?? base
    }

    static func tuned(_ color: Color, for scheme: ColorScheme) -> Color {
        let ui = UIColor(color)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0

        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return color
        }

        let isGrey = s < 0.08

        if scheme == .dark {
            return Color(
                hue: h,
                saturation: isGrey ? s : min(max(s, 0.35), 0.9),
                brightness: min(max(b, 0.35), 0.6)
            )
        } else {
            return Color(
                hue: h,
                saturation: isGrey ? s : min(max(s, 0.2), 0.55),
                brightness: min(max(b, 0.85), 1.0)
            )
        }
    }

    func accent(for scheme: ColorScheme) -> Color {
        for color in [base, accentA, accentB] {
            let ui = UIColor(color)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0

            if ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a), s >= 0.12 {
                return Color(
                    hue: h,
                    saturation: min(max(s, 0.5), 0.85),
                    brightness: scheme == .dark ? 0.9 : 0.75
                )
            }
        }

        return Theme.accent
    }
}

// MARK: - Tint modifier

private struct AlbumTintModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    @AppStorage(AppSettings.dynamicBackgroundKey)
    private var dynamicEnabled = true

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @State private var accent: Color = Theme.accent

    func body(content: Content) -> some View {
        content
            .tint(accent)
            .environment(\.albumAccent, accent)
            .onAppear {
                accent = makeAccent()
            }
            .onChange(of: queue.currentEntry?.id) { _, _ in
                withAnimation(.easeInOut(duration: 1.2)) {
                    accent = makeAccent()
                }
            }
            .onChange(of: dynamicEnabled) { _, _ in
                withAnimation(.easeInOut(duration: 0.8)) {
                    accent = makeAccent()
                }
            }
            .onChange(of: scheme) { _, _ in
                accent = makeAccent()
            }
    }

    private func makeAccent() -> Color {
        guard
            dynamicEnabled,
            let artwork = queue.currentEntry?.artwork,
            let palette = AlbumPalette(artwork: artwork)
        else {
            return Theme.accent
        }

        return palette.accent(for: scheme)
    }
}

extension View {
    func albumTint() -> some View {
        modifier(AlbumTintModifier())
    }
}
