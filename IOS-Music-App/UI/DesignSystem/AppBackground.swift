import SwiftUI
import MusicKit

enum AppSettings {
    static let dynamicBackgroundKey = "dynamicBackgroundEnabled"
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    @AppStorage(AppSettings.dynamicBackgroundKey)
    private var dynamicEnabled = true

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @State private var palette: AlbumPalette = .standard

    var body: some View {
        ZStack {
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(red: 0.05, green: 0.05, blue: 0.12), Color(red: 0.10, green: 0.06, blue: 0.20)]
                    : [Color(red: 0.93, green: 0.94, blue: 1.0), Color(red: 0.97, green: 0.93, blue: 1.0)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Rectangle()
                .fill(AlbumPalette.tuned(palette.base, for: scheme))
                .opacity(scheme == .dark ? 0.45 : 0.22)

            Circle()
                .fill(AlbumPalette.tuned(palette.accentA, for: scheme).opacity(scheme == .dark ? 0.45 : 0.30))
                .frame(width: 320)
                .blur(radius: 90)
                .offset(x: -120, y: -260)

            Circle()
                .fill(AlbumPalette.tuned(palette.accentB, for: scheme).opacity(scheme == .dark ? 0.35 : 0.25))
                .frame(width: 280)
                .blur(radius: 90)
                .offset(x: 140, y: 280)
        }
        .ignoresSafeArea()
        .onAppear {
            palette = makePalette()
        }
        .onChange(of: queue.currentEntry?.id) { _, _ in
            withAnimation(.easeInOut(duration: 1.2)) {
                palette = makePalette()
            }
        }
        .onChange(of: dynamicEnabled) { _, _ in
            withAnimation(.easeInOut(duration: 0.8)) {
                palette = makePalette()
            }
        }
    }

    private func makePalette() -> AlbumPalette {
        guard
            dynamicEnabled,
            let artwork = queue.currentEntry?.artwork,
            let palette = AlbumPalette(artwork: artwork)
        else {
            return .standard
        }

        return palette
    }
}

extension View {
    func appBackground() -> some View {
        background { AppBackground() }
    }
}
