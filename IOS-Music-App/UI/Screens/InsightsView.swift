import SwiftUI
import SwiftData
import Charts

private enum InsightRange: String, CaseIterable, Identifiable {
    case week = "7 Days"
    case month = "30 Days"
    case all = "All Time"

    var id: String { rawValue }

    var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .all: nil
        }
    }
}

private struct DayCount: Identifiable {
    let date: Date
    let plays: Int
    var id: Date { date }
}

private struct WeekHours: Identifiable {
    let weekStart: Date
    let hours: Double
    var id: Date { weekStart }
}

private struct HourCount: Identifiable {
    let hour: Int
    let plays: Int
    var id: Int { hour }
}

struct InsightsView: View {
    @Query(sort: \PlayEvent.playedAt, order: .reverse)
    private var allEvents: [PlayEvent]

    @State private var range: InsightRange = .week
    
    @Query private var allTracks: [PlaylistTrack]

    // MARK: - Derived data

    private var events: [PlayEvent] {
        guard
            let days = range.days,
            let cutoff = Calendar.current.date(
                byAdding: .day, value: -days, to: .now
            )
        else {
            return allEvents
        }

        return allEvents.filter { $0.playedAt >= cutoff }
    }
    
    private var topPlaylists: [(name: String, plays: Int)] {
        var owner: [String: String] = [:]

        for track in allTracks {
            if let id = track.musicItemID,
               let name = track.playlist?.name,
               owner[id] == nil {
                owner[id] = name
            }
        }

        var counts: [String: Int] = [:]

        for event in events {
            if let id = event.musicItemID, let name = owner[id] {
                counts[name, default: 0] += 1
            }
        }

        return counts
            .map { (name: $0.key, plays: $0.value) }
            .sorted { $0.plays > $1.plays }
    }

    private var streaks: (current: Int, longest: Int) {
        let cal = Calendar.current
        let days = Set(allEvents.map { cal.startOfDay(for: $0.playedAt) })

        guard !days.isEmpty else { return (0, 0) }

        let sorted = days.sorted()
        var longest = 1
        var run = 1

        for index in 1..<sorted.count {
            if cal.date(byAdding: .day, value: 1, to: sorted[index - 1]) == sorted[index] {
                run += 1
                longest = max(longest, run)
            } else {
                run = 1
            }
        }

        var current = 0
        var day = cal.startOfDay(for: .now)

        if !days.contains(day), let yesterday = cal.date(byAdding: .day, value: -1, to: day) {
            day = yesterday
        }

        while days.contains(day) {
            current += 1

            guard let previous = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }

        return (current, longest)
    }

    private var weeklyHours: [WeekHours] {
        let cal = Calendar.current

        let grouped = Dictionary(grouping: allEvents) {
            cal.dateInterval(of: .weekOfYear, for: $0.playedAt)?.start ?? $0.playedAt
        }

        let thisWeek = cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now

        return (0..<8).reversed().compactMap { offset in
            guard let week = cal.date(byAdding: .weekOfYear, value: -offset, to: thisWeek) else {
                return nil
            }

            let seconds = grouped[week]?.reduce(0) { $0 + $1.effectiveListenSeconds } ?? 0
            return WeekHours(weekStart: week, hours: seconds / 3600)
        }
    }
    
    private var streakCards: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: Theme.Spacing.s + 2
        ) {
            summaryCard("Current streak", "\(streaks.current) days", "flame.fill")
            summaryCard("Longest streak", "\(streaks.longest) days", "trophy.fill")
        }
    }

    private var weeklyChart: some View {
        card(title: "Listening hours per week") {
            Chart(weeklyHours) { item in
                BarMark(
                    x: .value("Week", item.weekStart, unit: .weekOfYear),
                    y: .value("Hours", item.hours)
                )
                .foregroundStyle(Color.accentColor.gradient)
            }
            .frame(height: 160)
        }
    }

    private var topPlaylistsSection: some View {
        card(title: "Most played playlists") {
            VStack(spacing: 0) {
                ForEach(Array(topPlaylists.prefix(10).enumerated()), id: \.element.name) { index, playlist in
                    row(
                        rank: index + 1,
                        title: playlist.name,
                        subtitle: nil,
                        trailing: "\(playlist.plays) plays"
                    )
                }
            }
        }
    }

    private var chartDays: Int { range.days ?? 30 }

    private var dailyPlays: [DayCount] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)

        let counts = Dictionary(grouping: events) {
            cal.startOfDay(for: $0.playedAt)
        }
        .mapValues(\.count)

        return (0..<chartDays).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else {
                return nil
            }

            return DayCount(date: day, plays: counts[day] ?? 0)
        }
    }

    private var hourlyPlays: [HourCount] {
        let counts = Dictionary(grouping: events) {
            Calendar.current.component(.hour, from: $0.playedAt)
        }
        .mapValues(\.count)

        return (0..<24).map { HourCount(hour: $0, plays: counts[$0] ?? 0) }
    }

    private var topArtists: [(name: String, plays: Int)] {
        Dictionary(grouping: events, by: \.artistName)
            .map { (name: $0.key, plays: $0.value.count) }
            .sorted { $0.plays > $1.plays }
    }

    private var topSongs: [(title: String, artist: String, plays: Int)] {
        Dictionary(grouping: events) { "\($0.title)|\($0.artistName)" }
            .values
            .compactMap { group -> (title: String, artist: String, plays: Int)? in
                guard let first = group.first else { return nil }
                return (first.title, first.artistName, group.count)
            }
            .sorted { $0.plays > $1.plays }
    }

    private var listeningSeconds: Double {
        events.reduce(0) { $0 + $1.effectiveListenSeconds }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.l) {
                    Picker("Range", selection: $range) {
                        ForEach(InsightRange.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)

                    if events.isEmpty {
                        ContentUnavailableView(
                            "No Plays in This Period",
                            systemImage: "chart.bar",
                            description: Text("Play some music and your insights will build up here.")
                        )
                        .padding(.top, 40)
                    } else {
                        summaryGrid
                        streakCards
                        dailyChart
                        weeklyChart
                        hourChart
                        topPlaylistsSection
                        topArtistsSection
                        topSongsSection
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.l)
            }
            .background { AppBackground() }
            .navigationTitle("Insights")
        }
    }

    // MARK: - Sections

    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: Theme.Spacing.s + 2
        ) {
            summaryCard("Plays", "\(events.count)", "play.fill")
            summaryCard("Listening time", formattedDuration(listeningSeconds), "clock.fill")
            summaryCard("Artists", "\(topArtists.count)", "person.2.fill")
            summaryCard("Songs", "\(topSongs.count)", "music.note")
        }
    }

    private func summaryCard(
        _ title: String,
        _ value: String,
        _ icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(value)
                .font(.title2.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(
            .thinMaterial,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    private var dailyChart: some View {
        card(title: "Plays per day") {
            Chart(dailyPlays) { item in
                BarMark(
                    x: .value("Day", item.date, unit: .day),
                    y: .value("Plays", item.plays)
                )
                .foregroundStyle(Color.accentColor.gradient)
            }
            .frame(height: 180)
        }
    }

    private var hourChart: some View {
        card(title: "When you listen") {
            Chart(hourlyPlays) { item in
                BarMark(
                    x: .value("Hour", item.hour),
                    y: .value("Plays", item.plays)
                )
                .foregroundStyle(Color.accentColor.gradient)
            }
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23])
            }
            .frame(height: 140)
        }
    }

    private var topArtistsSection: some View {
        card(title: "Top artists") {
            VStack(spacing: 0) {
                ForEach(Array(topArtists.prefix(10).enumerated()), id: \.element.name) { index, artist in
                    row(
                        rank: index + 1,
                        title: artist.name,
                        subtitle: nil,
                        trailing: "\(artist.plays) plays"
                    )
                }
            }
        }
    }

    private var topSongsSection: some View {
        card(title: "Top songs") {
            VStack(spacing: 0) {
                ForEach(Array(topSongs.prefix(10).enumerated()), id: \.offset) { index, song in
                    row(
                        rank: index + 1,
                        title: song.title,
                        subtitle: song.artist,
                        trailing: "\(song.plays) plays"
                    )
                }
            }
        }
    }

    // MARK: - Building blocks

    private func card<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + 2) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(
            .thinMaterial,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    private func row(
        rank: Int,
        title: String,
        subtitle: String?,
        trailing: String
    ) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Text("\(rank)")
                .font(.headline)
                .foregroundStyle(.secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)

                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Text(trailing)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Theme.Spacing.s)
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let totalMinutes = Int(seconds / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
