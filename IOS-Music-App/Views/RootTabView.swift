import SwiftUI
import SwiftData
import MusicKit
import Combine

enum AppTab: Hashable {
    case home
    case library
    case search
    case insights
    case profile
}

struct RootTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject private var queue =
        ApplicationMusicPlayer.shared.queue

    @State private var selection: AppTab = .home
    @State private var lastLoggedEntryID: String?

    @State private var currentEvent: PlayEvent?
    @State private var lastPlaybackTime: TimeInterval?

    private let listenTicker = Timer.publish(every: 1, on: .main, in: .common)
        .autoconnect()

    var body: some View {
        
        let _ = Self._printChanges()
        
        Group {
            if #available(iOS 18, *) {
                modernTabs
            } else {
                classicTabs
            }
        }
        .albumTint()
        .onChange(of: queue.currentEntry?.id) { _, _ in
            logPlay()
        }
        .onReceive(listenTicker) { _ in
            trackListening()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                try? modelContext.save()
            }
        }
    }

    // MARK: - iOS 18+

    @available(iOS 18, *)
    private var modernTabs: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView().nowPlayingInset()
            }

            Tab("Library", systemImage: "music.note.list", value: AppTab.library) {
                LibraryView().nowPlayingInset()
            }

            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
                SearchScreen().nowPlayingInset()
            }

            Tab("Insights", systemImage: "chart.bar.fill", value: AppTab.insights) {
                InsightsView().nowPlayingInset()
            }

            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfileView().nowPlayingInset()
            }
        }
    }

    // MARK: - iOS 17

    private var classicTabs: some View {
        TabView(selection: $selection) {
            HomeView()
                .nowPlayingInset()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)

            LibraryView()
                .nowPlayingInset()
                .tabItem { Label("Library", systemImage: "music.note.list") }
                .tag(AppTab.library)

            SearchScreen()
                .nowPlayingInset()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(AppTab.search)

            InsightsView()
                .nowPlayingInset()
                .tabItem { Label("Insights", systemImage: "chart.bar.fill") }
                .tag(AppTab.insights)

            ProfileView()
                .nowPlayingInset()
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                .tag(AppTab.profile)
        }
    }

    // MARK: - Listening log

    private func logPlay() {
        guard
            let entry = queue.currentEntry,
            entry.id != lastLoggedEntryID
        else {
            return
        }

        lastLoggedEntryID = entry.id

        try? modelContext.save()

        var duration: Double = 0
        var itemID: String?

        if case let .song(song)? = entry.item {
            duration = song.duration ?? 0
            itemID = song.id.rawValue
        }

        let event = PlayEvent(
            title: entry.title,
            artistName: entry.subtitle ?? "Unknown Artist",
            musicItemID: itemID,
            duration: duration,
            listenedSeconds: 0
        )

        modelContext.insert(event)
        try? modelContext.save()

        currentEvent = event
        lastPlaybackTime = nil
    }

    private func trackListening() {
        guard let event = currentEvent else { return }

        let player = ApplicationMusicPlayer.shared
        let time = player.playbackTime

        defer { lastPlaybackTime = time }

        guard
            player.state.playbackStatus == .playing,
            let last = lastPlaybackTime
        else {
            return
        }

        let delta = time - last

        guard delta > 0, delta <= 2.5 else { return }

        event.listenedSeconds = (event.listenedSeconds ?? 0) + delta
    }
}

extension View {
    func nowPlayingInset() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            NowPlayingBar()
        }
    }
}
