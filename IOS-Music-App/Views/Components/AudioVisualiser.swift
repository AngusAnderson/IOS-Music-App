import SwiftUI

struct AudioVisualiser: View {
    var isPlaying: Bool
    var barCount: Int = 5
    var color: Color? = nil
    
    @Environment(\.albumAccent) private var albumAccent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var transitionStart: Date = .distantPast
    @State private var isSettled = true

    private let restLevel = 0.18
    private let riseDuration = 0.3
    private let fallDuration = 0.6
    private let stagger = 0.05

    private var animates: Bool {
        isPlaying && !reduceMotion
    }

    private var settleDelay: Double {
        fallDuration + stagger * Double(max(barCount, 1)) + 0.1
    }

    var body: some View {
        let tint = color ?? albumAccent
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isSettled)) { timeline in
            Canvas { context, size in
                let count = max(barCount, 1)
                let spacing: CGFloat = count > 8 ? 2 : 3
                let totalSpacing = spacing * CGFloat(count - 1)
                let barWidth = max((size.width - totalSpacing) / CGFloat(count), 1)
                let time = timeline.date.timeIntervalSinceReferenceDate

                for index in 0..<count {
                    let live = level(for: index, at: time)
                    let amount = intensity(for: index, at: timeline.date)
                    let level = restLevel + (live - restLevel) * amount

                    let height = max(barWidth, size.height * level)
                    let rect = CGRect(
                        x: CGFloat(index) * (barWidth + spacing),
                        y: (size.height - height) / 2,
                        width: barWidth,
                        height: height
                    )

                    context.fill(
                        Path(roundedRect: rect, cornerRadius: barWidth / 2),
                        with: .color(tint)
                    )
                }
            }
        }
        .onChange(of: animates) { _, _ in
            transitionStart = Date()
        }
        .task(id: animates) {
            if animates {
                isSettled = false
            } else {
                isSettled = false

                do {
                    try await Task.sleep(for: .seconds(settleDelay))
                } catch {
                    return
                }

                isSettled = true
            }
        }
        .accessibilityHidden(true)
    }

    private func intensity(for index: Int, at date: Date) -> Double {
        if reduceMotion { return 0 }

        let duration = animates ? riseDuration : fallDuration
        let elapsed = date.timeIntervalSince(transitionStart)
            - Double(index) * stagger

        let progress = min(max(elapsed / duration, 0), 1)
        let eased = 1 - pow(1 - progress, 3)

        return animates ? eased : 1 - eased
    }

    private func level(for index: Int, at time: TimeInterval) -> Double {
        let i = Double(index)
        let slow = sin(time * (2.1 + 0.7 * i) + i * 1.3)
        let fast = sin(time * (3.7 + 0.4 * i) + i * 2.1)

        return 0.2 + 0.8 * (0.5 + 0.25 * slow + 0.25 * fast)
    }
}
