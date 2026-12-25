import SwiftUI

/// A short-lived event shown in the closed island's wings for a few seconds.
struct LiveEvent: Equatable, Identifiable {
    enum Kind: Equatable {
        case charging(percent: Int)
        case unplugged(percent: Int)
        case lowBattery(percent: Int)
        case headphones(name: String, connected: Bool, battery: Int?)
        case timerDone(title: String)
        case downloaded(name: String)
    }

    let id = UUID()
    let kind: Kind

    var symbol: String {
        switch kind {
        case .charging: "battery.100percent.bolt"
        case .unplugged(let p), .lowBattery(let p): BatteryGlyph.symbol(for: p)
        case .headphones(let name, _, _): name.localizedCaseInsensitiveContains("airpods") ? "airpods" : "headphones"
        case .timerDone: "timer"
        case .downloaded: "arrow.down.circle.fill"
        }
    }

    var tint: Color {
        switch kind {
        case .charging: .green
        case .unplugged(let p): BatteryGlyph.tint(for: p)
        case .lowBattery(let p): BatteryGlyph.tint(for: p)
        case .headphones(_, let connected, _): connected ? .blue : .white.opacity(0.6)
        case .timerDone: .orange
        case .downloaded: .blue
        }
    }

    var trailingText: String {
        switch kind {
        case .charging(let p), .unplugged(let p), .lowBattery(let p): "\(p)%"
        case .headphones(_, let connected, let battery):
            if let battery, connected { "\(battery)%" } else { connected ? "On" : "Off" }
        case .timerDone: "Done"
        case .downloaded: "Done"
        }
    }
}

enum BatteryGlyph {
    /// White when fine, yellow when getting low, red when nearly empty.
    static func tint(for percent: Int) -> Color {
        switch percent {
        case ...10: .red
        case ...25: .yellow
        default: .white.opacity(0.85)
        }
    }

    static func symbol(for percent: Int) -> String {
        switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

/// Queue of transient events; each is shown for `duration` seconds.
@MainActor
@Observable
final class ActivityCenter {
    private(set) var current: LiveEvent?
    @ObservationIgnored private var queue: [LiveEvent] = []
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func post(_ kind: LiveEvent.Kind, duration: TimeInterval = 3) {
        queue.append(LiveEvent(kind: kind))
        if current == nil { showNext(duration: duration) }
    }

    private func showNext(duration: TimeInterval) {
        guard !queue.isEmpty else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { current = nil }
            return
        }
        let next = queue.removeFirst()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { current = next }
        Haptics.tap()
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.showNext(duration: duration)
        }
    }
}

/// Closed-state wings for a transient event.
struct LiveEventWings {
    struct Leading: View {
        let event: LiveEvent
        var body: some View {
            Image(systemName: event.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(event.tint)
                .symbolEffect(.bounce, value: event.id)
                .padding(.leading, 8)
        }
    }

    struct Trailing: View {
        let event: LiveEvent
        var body: some View {
            Text(event.trailingText)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(event.tint)
                .padding(.trailing, 8)
                .contentTransition(.numericText())
        }
    }
}
