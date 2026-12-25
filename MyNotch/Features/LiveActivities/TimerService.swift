import AppKit
import SwiftUI

/// Quick countdown timers. Several can run at once; the soonest shows in the closed island.
/// When one ends, an alarm repeats until you press Stop (or Repeat to run it again).
@MainActor
@Observable
final class TimerService {
    struct Countdown: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var total: TimeInterval
        var endDate: Date?
        var pausedRemaining: TimeInterval?

        func remaining(at date: Date) -> TimeInterval {
            if let pausedRemaining { return pausedRemaining }
            guard let endDate else { return 0 }
            return max(0, endDate.timeIntervalSince(date))
        }
    }

    private(set) var timers: [Countdown] = []
    /// The timer that just ended and is ringing, waiting for Stop or Repeat.
    private(set) var ringing: Countdown?

    @ObservationIgnored private let activities: ActivityCenter
    @ObservationIgnored private var tick: Timer?
    @ObservationIgnored private var alarm: Task<Void, Never>?

    init(activities: ActivityCenter) {
        self.activities = activities
    }

    var isActive: Bool { !timers.isEmpty }
    var isRinging: Bool { ringing != nil }

    /// The timer that ends first (running ones before paused ones).
    var soonest: Countdown? {
        timers.min { a, b in
            switch (a.endDate, b.endDate) {
            case let (x?, y?): x < y
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): a.remaining(at: .now) < b.remaining(at: .now)
            }
        }
    }

    func remaining(at date: Date = Date()) -> TimeInterval {
        soonest?.remaining(at: date) ?? 0
    }

    func start(minutes: Double, title: String? = nil) {
        let total = minutes * 60
        let label = title ?? (minutes < 1 ? "\(Int(total))s timer" : "\(Int(minutes))m timer")
        timers.append(Countdown(title: label, total: total, endDate: Date().addingTimeInterval(total)))
        schedule()
    }

    func togglePause(_ id: UUID) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        if let paused = timers[index].pausedRemaining {
            timers[index].endDate = Date().addingTimeInterval(paused)
            timers[index].pausedRemaining = nil
        } else if let end = timers[index].endDate {
            timers[index].pausedRemaining = max(0, end.timeIntervalSinceNow)
            timers[index].endDate = nil
        }
    }

    func cancel(_ id: UUID) {
        timers.removeAll { $0.id == id }
        if timers.isEmpty { tick?.invalidate() }
    }

    /// Stop the ringing alarm.
    func stopAlarm() {
        alarm?.cancel()
        alarm = nil
        ringing = nil
    }

    /// Stop the alarm and run the same timer again.
    func repeatLast() {
        guard let last = ringing else { return }
        stopAlarm()
        start(minutes: last.total / 60, title: last.title)
    }

    private func schedule() {
        guard tick == nil || tick?.isValid == false else { return }
        tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private func check() {
        let now = Date()
        let finished = timers.filter { $0.endDate.map { $0 <= now } ?? false }
        guard !finished.isEmpty else { return }
        timers.removeAll { t in finished.contains { $0.id == t.id } }
        if timers.isEmpty { tick?.invalidate() }
        guard let done = finished.last else { return }
        activities.post(.timerDone(title: done.title), duration: 4)
        ring(done)
    }

    private func ring(_ countdown: Countdown) {
        ringing = countdown
        alarm?.cancel()
        alarm = Task { [weak self] in
            // Chime every 2 s for up to a minute, or until Stop / Repeat.
            for _ in 0..<30 {
                guard !Task.isCancelled else { return }
                NSSound(named: NSSound.Name("Glass"))?.play()
                try? await Task.sleep(for: .seconds(2))
            }
            self?.ringing = nil
        }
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

/// Quick timers for the Home sidebar: presets that can stack, the soonest running timer,
/// and Stop / Repeat while an alarm rings.
struct QuickTimerRow: View {
    @Environment(TimerService.self) private var timer

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let ringing = timer.ringing {
                HStack(spacing: 5) {
                    Image(systemName: "alarm.waves.left.and.right.fill")
                        .foregroundStyle(.orange)
                        .symbolEffect(.pulse, options: .repeating)
                    Text(ringing.title)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button("Repeat") { timer.repeatLast() }
                        .buttonStyle(CapsuleButtonStyle(tint: .white.opacity(0.85)))
                    Button("Stop") { timer.stopAlarm() }
                        .buttonStyle(CapsuleButtonStyle(tint: .orange))
                }
                .font(.system(size: 10.5, weight: .semibold))
            } else if let soonest = timer.soonest {
                HStack(spacing: 6) {
                    Image(systemName: "timer").foregroundStyle(.orange)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(CountdownFormat.string(soonest.remaining(at: context.date)))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    if timer.timers.count > 1 {
                        Text("+\(timer.timers.count - 1)")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 4)
                            .background(Capsule().fill(.white.opacity(0.12)))
                            .help(timer.timers.map(\.title).joined(separator: ", "))
                    }
                    Spacer(minLength: 0)
                    iconButton(soonest.pausedRemaining != nil ? "play.fill" : "pause.fill") {
                        timer.togglePause(soonest.id)
                    }
                    iconButton("xmark") { timer.cancel(soonest.id) }
                }
                .font(.system(size: 11, weight: .semibold))
            }
            HStack(spacing: 4) {
                Image(systemName: timer.isActive ? "plus" : "timer")
                    .font(.system(size: 10, weight: .semibold))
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
                    .foregroundStyle(power.isPluggedIn ? .green : BatteryGlyph.tint(for: power.percent))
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
