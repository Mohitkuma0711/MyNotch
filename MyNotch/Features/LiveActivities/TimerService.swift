import AppKit
import SwiftUI

/// A simple countdown (quick timers). Shown in the closed island while running.
@MainActor
@Observable
final class TimerService {
    private(set) var title = "Timer"
    private(set) var total: TimeInterval = 0
    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?

    @ObservationIgnored private let activities: ActivityCenter
    @ObservationIgnored private var tick: Timer?

    init(activities: ActivityCenter) {
        self.activities = activities
    }

    var isActive: Bool { endDate != nil || pausedRemaining != nil }
    var isPaused: Bool { pausedRemaining != nil }

    func remaining(at date: Date = Date()) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        guard let endDate else { return 0 }
        return max(0, endDate.timeIntervalSince(date))
    }

    func start(minutes: Double, title: String = "Timer") {
        self.title = title
        total = minutes * 60
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(total)
        schedule()
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSinceNow)
        self.endDate = nil
        tick?.invalidate()
    }

    func resume() {
        guard let pausedRemaining else { return }
        endDate = Date().addingTimeInterval(pausedRemaining)
        self.pausedRemaining = nil
        schedule()
    }

    func cancel() {
        endDate = nil
        pausedRemaining = nil
        tick?.invalidate()
    }

    private func schedule() {
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private func check() {
        guard let endDate, endDate <= Date() else { return }
        cancel()
        NSSound(named: NSSound.Name("Glass"))?.play()
        activities.post(.timerDone(title: title), duration: 5)
    }
}

enum CountdownFormat {
    static func string(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Closed wings while a countdown runs.
struct CountdownWings {
    struct Leading: View {
        let symbol: String
        let tint: Color
        var body: some View {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.leading, 8)
        }
    }

    struct Trailing: View {
        let remaining: () -> TimeInterval
        let tint: Color
        var body: some View {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(CountdownFormat.string(remaining()))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(tint)
                    .padding(.trailing, 8)
            }
        }
    }
}

/// Quick timer row for the Home sidebar.
struct QuickTimerRow: View {
    @Environment(TimerService.self) private var timer

    var body: some View {
        if timer.isActive {
            HStack(spacing: 6) {
                Image(systemName: "timer").foregroundStyle(.orange)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(CountdownFormat.string(timer.remaining(at: context.date)))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                iconButton(timer.isPaused ? "play.fill" : "pause.fill") {
                    timer.isPaused ? timer.resume() : timer.pause()
                }
                iconButton("xmark") { timer.cancel() }
            }
            .font(.system(size: 11, weight: .semibold))
        } else {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                ForEach([1, 5, 10, 30], id: \.self) { minutes in
                    Button("\(minutes)m") { timer.start(minutes: Double(minutes)) }
                        .buttonStyle(CapsuleButtonStyle(tint: .white.opacity(0.8)))
                        .font(.system(size: 10, weight: .semibold))
                }
            }
        }
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

/// Battery row for the Home sidebar.
struct BatteryRow: View {
    @Environment(PowerService.self) private var power

    var body: some View {
        if power.hasBattery {
            HStack(spacing: 5) {
                Image(systemName: power.isPluggedIn ? "battery.100percent.bolt" : BatteryGlyph.symbol(for: power.percent))
                    .foregroundStyle(power.isPluggedIn ? .green : (power.percent <= 20 ? .red : .white.opacity(0.8)))
                Text("\(power.percent)%")
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.8))
                if let minutes = power.minutesToFull, power.isCharging {
                    Text("· full in \(minutes / 60)h \(minutes % 60)m")
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .font(.system(size: 11, weight: .medium))
        }
    }
}
