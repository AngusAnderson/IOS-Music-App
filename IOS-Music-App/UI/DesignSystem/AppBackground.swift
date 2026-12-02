import SwiftUI

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(red: 0.05, green: 0.05, blue: 0.12), Color(red: 0.10, green: 0.06, blue: 0.20)]
                    : [Color(red: 0.93, green: 0.94, blue: 1.0), Color(red: 0.97, green: 0.93, blue: 1.0)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Theme.accent.opacity(scheme == .dark ? 0.35 : 0.25))
                .frame(width: 320)
                .blur(radius: 90)
                .offset(x: -120, y: -260)

            Circle()
                .fill(Color.pink.opacity(scheme == .dark ? 0.25 : 0.20))
                .frame(width: 280)
                .blur(radius: 90)
                .offset(x: 140, y: 280)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func appBackground() -> some View {
        background { AppBackground() }
    }
}
