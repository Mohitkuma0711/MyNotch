import SwiftUI

struct CalendarTabView: View {
    @Environment(CalendarService.self) private var calendar

    var body: some View {
        switch calendar.access {
        case .notDetermined:
            permissionPrompt(message: "See upcoming events and join meetings from the notch.", button: "Allow Calendar Access") {
                calendar.requestAccess()
            }
        case .denied:
            permissionPrompt(message: "Calendar access is off for MyNotch.", button: "Open Privacy Settings") {
                calendar.openPrivacySettings()
            }
        case .granted:
            if calendar.events.isEmpty {
                TabPlaceholder(title: "All clear", symbol: "calendar.badge.checkmark", message: "No more events today or tomorrow")
            } else {
                eventList
            }
        }
    }

    private var eventList: some View {
        TimelineView(.everyMinute) { context in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 4, pinnedViews: []) {
                    ForEach(groups(), id: \.title) { group in
                        Text(group.title.uppercased())
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.4))
                            .padding(.top, 4)
                        ForEach(group.events) { event in
                            EventRow(event: event, now: context.date)
                        }
                    }
                }
            }
        }
    }

    private func groups() -> [(title: String, events: [CalendarEvent])] {
        let cal = Calendar.current
        let today = calendar.events.filter { cal.isDateInToday($0.start) || ($0.start < Date() && !cal.isDateInTomorrow($0.start)) }
        let tomorrow = calendar.events.filter { cal.isDateInTomorrow($0.start) }
        return [("Today", today), ("Tomorrow", tomorrow)].filter { !$0.1.isEmpty }
    }

    private func permissionPrompt(message: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
            Button(button, action: action)
                .buttonStyle(CapsuleButtonStyle(tint: .white))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EventRow: View {
    let event: CalendarEvent
    let now: Date

    private var isSoon: Bool {
        event.isHappening(at: now) || event.start.timeIntervalSince(now) < 10 * 60
    }

    var body: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(event.color)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let meeting = event.meeting {
                JoinButton(meeting: meeting, prominent: isSoon)
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(event.isHappening(at: now) ? 0.08 : 0)))
    }

    private var subtitle: String {
        var parts: [String] = []
        if event.isAllDay {
            parts.append("All day")
        } else if event.isHappening(at: now) {
            parts.append("Now · until \(event.end.formatted(date: .omitted, time: .shortened))")
        } else {
            parts.append("\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
        }
        if let location = event.location, !location.isEmpty, event.meeting == nil { parts.append(location) }
        return parts.joined(separator: " · ")
    }
}

struct JoinButton: View {
    let meeting: MeetingLink
    var prominent: Bool

    var body: some View {
        Button {
            NSWorkspace.shared.open(meeting.url)
        } label: {
            Label("Join", systemImage: "video.fill")
                .font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(CapsuleButtonStyle(tint: prominent ? .green : .white.opacity(0.85), filled: prominent))
        .help("Join \(meeting.service.rawValue) meeting")
    }
}

struct CapsuleButtonStyle: ButtonStyle {
    var tint: Color
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundStyle(filled ? Color.black : tint)
            .background(Capsule().fill(filled ? tint : Color.white.opacity(0.12)))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Compact "up next" card for the Home sidebar.
struct NextEventCard: View {
    @Environment(CalendarService.self) private var calendar

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let event = calendar.nextEvent(after: context.date) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(event.isHappening(at: context.date) ? "NOW" : relative(event.start, from: context.date))
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(event.color)
                    Text(event.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if let meeting = event.meeting {
                        JoinButton(meeting: meeting, prominent: event.start.timeIntervalSince(context.date) < 600)
                            .padding(.top, 2)
                    }
                }
            } else if calendar.access == .granted {
                Text("No more events")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
    }

    private func relative(_ date: Date, from now: Date) -> String {
        let minutes = Int(date.timeIntervalSince(now) / 60)
        if minutes < 60 { return "IN \(max(minutes, 1)) MIN" }
        return date.formatted(date: .omitted, time: .shortened).uppercased()
    }
}
