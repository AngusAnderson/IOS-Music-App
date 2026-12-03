import SwiftUI
import SwiftData

enum ProfileKeys {
    static let name = "profileName"
    static let handle = "profileHandle"
}

struct ProfileView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \PlayEvent.playedAt, order: .reverse)
    private var events: [PlayEvent]

    @AppStorage(ProfileKeys.name) private var name = "Your Name"
    @AppStorage(ProfileKeys.handle) private var handle = "you"

    @State private var photo: UIImage?
    @State private var playlistCount = 0
    @State private var songCount = 0

    @State private var showingEdit = false
    @State private var showingSettings = false

    // MARK: - Stats

    private var totalPlays: Int { events.count }

    private var listeningSeconds: Double {
        events.reduce(0) { $0 + $1.effectiveListenSeconds }
    }

    private var artistCounts: [(name: String, plays: Int)] {
        Dictionary(grouping: events, by: \.artistName)
            .map { (name: $0.key, plays: $0.value.count) }
            .sorted { $0.plays > $1.plays }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    hero

                    VStack(spacing: Theme.Spacing.l) {
                        statsRow
                        insightCards

                        if !artistCounts.isEmpty {
                            topArtistsSection
                        }

                        if !events.isEmpty {
                            recentSection
                        } else {
                            emptyHint
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.top, Theme.Spacing.l + 8)
                    .padding(.bottom, Theme.Spacing.l)
                }
            }
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea(.container, edges: .top)
            .background {
                AppBackground()
                    .environment(\.colorScheme, .dark)
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .sheet(isPresented: $showingEdit, onDismiss: {
            photo = ProfilePhoto.load()
        }) {
            EditAccountSheet()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .task {
            photo = ProfilePhoto.load()
            loadCounts()
        }
    }

    // MARK: - Hero

    private var hero: some View {
        ZStack(alignment: .bottom) {
            heroImage
                .frame(height: 560)
                .frame(maxWidth: .infinity)
                .clipped()
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.5),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            VStack(spacing: 6) {
                Text(name.isEmpty ? "Your Name" : name)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                Text("@\(handle)")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.65))

                Button {
                    showingEdit = true
                } label: {
                    Text("Edit account")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, Theme.Spacing.m)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.m)
        }
        .frame(height: 560)
    }

    @ViewBuilder
    private var heroImage: some View {
        if let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                AppBackground()
                    .environment(\.colorScheme, .dark)

                LinearGradient(
                    colors: [.white.opacity(0.18), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 180))
                    .foregroundStyle(.white.opacity(0.22))
                    .offset(y: -60)
            }
        }
    }

    // MARK: - Stats

    private var statsRow: some View {
        HStack {
            stat(playlistCount, "Playlists")
            stat(songCount, "Songs")
            stat(totalPlays, "Plays")
        }
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value.formatted(.number.notation(.compactName)))
                .font(.system(size: 34, weight: .semibold))
                .contentTransition(.numericText())

            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Cards

    private var insightCards: some View {
        HStack(spacing: Theme.Spacing.s + 2) {
            insightCard(
                title: "Listening time",
                value: formattedDuration(listeningSeconds),
                icon: "clock.fill"
            )

            insightCard(
                title: "Top artist",
                value: artistCounts.first?.name ?? "–",
                icon: "star.fill"
            )
        }
    }

    private func insightCard(
        title: String,
        value: String,
        icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(value)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(
            .thinMaterial,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    // MARK: - Lists

    private var topArtistsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            sectionTitle("Top artists")

            ForEach(
                Array(artistCounts.prefix(5).enumerated()),
                id: \.element.name
            ) { index, artist in
                HStack(spacing: Theme.Spacing.m) {
                    Text("\(index + 1)")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(width: 24)

                    Text(artist.name).lineLimit(1)

                    Spacer()

                    Text("\(artist.plays) plays")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, Theme.Spacing.s)
                .overlay(alignment: .bottom) {
                    Divider().opacity(0.3)
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            sectionTitle("Recently played")

            ForEach(events.prefix(8)) { event in
                HStack(spacing: Theme.Spacing.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title).lineLimit(1)

                        Text(event.artistName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(event.playedAt.formatted(.relative(presentation: .named)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, Theme.Spacing.s)
                .overlay(alignment: .bottom) {
                    Divider().opacity(0.3)
                }
            }
        }
    }

    private var emptyHint: some View {
        ContentUnavailableView(
            "No Listening Yet",
            systemImage: "waveform",
            description: Text("Play something and your stats will appear here.")
        )
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.title3.weight(.semibold))
    }

    // MARK: - Helpers

    private func loadCounts() {
        playlistCount = (try? modelContext.fetchCount(
            FetchDescriptor<PlaylistNode>()
        )) ?? 0

        songCount = (try? modelContext.fetchCount(
            FetchDescriptor<PlaylistTrack>()
        )) ?? 0
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let totalMinutes = Int(seconds / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
