import SwiftUI

struct ClaudeUsageTabView: View {
    @Environment(ClaudeUsageService.self) private var usage

    private let claudeOrange = Color(red: 0.85, green: 0.47, blue: 0.34)

    var body: some View {
        Group {
            if !usage.hasLogs {
                TabPlaceholder(title: "No Claude Code logs yet", symbol: "chart.bar", message: "Use Claude Code on this Mac and your token usage shows up here.")
            } else {
                HStack(alignment: .top, spacing: 14) {
                    blockCard
                        .frame(width: 168)
                    Divider().overlay(Color.white.opacity(0.08))
                    todayCard
                        .frame(maxWidth: .infinity)
                    Divider().overlay(Color.white.opacity(0.08))
                    sessionsCard
                        .frame(width: 150)
                }
            }
        }
        .onAppear { usage.beginViewing() }
        .onDisappear { usage.endViewing() }
    }

    // MARK: Current 5-hour window

    private var blockCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            label("5-hour window", symbol: "clock.fill")
            TimelineView(.periodic(from: .now, by: 30)) { context in
                if let block = usage.block, block.end > context.date {
                    let elapsed = context.date.timeIntervalSince(block.start) / block.end.timeIntervalSince(block.start)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(ClaudeUsageService.format(block.tokens))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        + Text(" tokens")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.12))
                                Capsule().fill(claudeOrange)
                                    .frame(width: geo.size.width * min(max(elapsed, 0), 1))
                            }
                        }
                        .frame(height: 5)
                        Text("Resets in \(Self.duration(block.end.timeIntervalSince(context.date))) · \(block.end.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                        Text("\(block.messages) responses since \(block.start.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.35))
                    }
                } else {
                    Text("No active window.\nThe next message starts a new 5-hour window.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer(minLength: 0)
            Text("From local logs · plan limits aren't shown")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.3))
        }
    }

    // MARK: Today and this week

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                label("Today", symbol: "sun.max.fill")
                Spacer()
                if usage.isLoading { ProgressView().controlSize(.mini) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ClaudeUsageService.format(usage.todayTokens))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("\(ClaudeUsageService.format(usage.todayOutput)) out · \(usage.todayMessages) responses")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
            HStack(spacing: 6) {
                ForEach(usage.todayModels.prefix(3)) { share in
                    Text("\(share.model) \(ClaudeUsageService.format(share.tokens))")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.white.opacity(0.1)))
                }
            }
            weekChart
        }
    }

    private var weekChart: some View {
        let peak = max(usage.week.map(\.tokens).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(usage.week) { day in
                let isToday = Calendar.current.isDateInToday(day.day)
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(isToday ? claudeOrange : .white.opacity(0.3))
                        .frame(height: max(2, 34 * CGFloat(day.tokens) / CGFloat(peak)))
                    Text(day.day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.white.opacity(isToday ? 0.8 : 0.4))
                }
                .frame(maxWidth: .infinity)
                .help("\(day.day.formatted(.dateTime.weekday(.wide))): \(ClaudeUsageService.format(day.tokens)) tokens")
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: Recent sessions

    private var sessionsCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            label("Recent sessions", symbol: "terminal.fill")
            ForEach(usage.sessions) { session in
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.project)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                    Text("\(session.lastActive.formatted(.relative(presentation: .named))) · \(ClaudeUsageService.format(session.tokens))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.4))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func label(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(claudeOrange)
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}
