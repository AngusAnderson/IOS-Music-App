import SwiftUI

struct PlaybackExtrasMenu: View {
    @EnvironmentObject private var playback: PlaybackService

    private var timerActive: Bool {
        playback.sleepTimerEndsAt != nil || playback.sleepAtEndOfSong
    }

    var body: some View {
        Menu {
            if !playback.availableFilters.isEmpty || playback.activeFilter != .none {
                Section("Play only") {
                    ForEach(playback.availableFilters) { filter in
                        Button {
                            Task { await playback.setFilter(filter) }
                        } label: {
                            if playback.activeFilter == filter {
                                Label(filter.title, systemImage: "checkmark")
                            } else {
                                Label(filter.title, systemImage: filter.systemImage)
                            }
                        }
                    }

                    if playback.activeFilter != .none {
                        Button("Restore full queue", systemImage: "arrow.uturn.backward") {
                            Task { await playback.setFilter(.none) }
                        }
                    }
                }
            }

            Section("Sleep timer") {
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) minutes", systemImage: "moon.zzz") {
                        playback.startSleepTimer(minutes: minutes)
                    }
                }

                Button("End of this song", systemImage: "music.note") {
                    playback.sleepAfterCurrentSong()
                }

                if timerActive {
                    Button("Cancel timer", systemImage: "xmark", role: .destructive) {
                        playback.cancelSleepTimer()
                    }
                }
            }
        } label: {
            Image(systemName: timerActive ? "moon.zzz.fill" : "ellipsis")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 40, height: 40)
                .background(.thinMaterial, in: Circle())
                .contentShape(Circle())
        }
    }
}
