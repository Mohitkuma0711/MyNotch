import AppKit
import EventKit
import SwiftUI

struct CalendarEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color
    let location: String?
    let meeting: MeetingLink?

    func isHappening(at date: Date) -> Bool { start <= date && date < end }
}

/// A video-call link found in an event's URL, location or notes.
struct MeetingLink: Equatable {
    enum Service: String {
        case zoom = "Zoom", meet = "Meet", teams = "Teams", webex = "Webex"
    }

    let url: URL
    let service: Service

    private static let patterns: [(Service, NSRegularExpression)] = [
        (.zoom, #"zoommtg://[^\s"<>]+"#),
        (.zoom, #"https?://(?:[\w-]+\.)*zoom\.us/(?:j|my|w|s)/[^\s"<>]+"#),
        (.meet, #"(?:https?://)?meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}[^\s"<>]*"#),
        (.teams, #"https?://teams\.microsoft\.com/l/meetup-join/[^\s"<>]+"#),
        (.teams, #"https?://teams\.live\.com/meet/[^\s"<>]+"#),
        (.webex, #"https?://(?:[\w-]+\.)*webex\.com/[^\s"<>]+"#),
    ].compactMap { service, pattern in
        (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])).map { (service, $0) }
    }

    static func find(in texts: [String?]) -> MeetingLink? {
        for text in texts.compactMap({ $0 }) where !text.isEmpty {
            let range = NSRange(text.startIndex..., in: text)
            for (service, regex) in patterns {
                if let match = regex.firstMatch(in: text, range: range),
                   let swiftRange = Range(match.range, in: text) {
                    let raw = text[swiftRange].trimmingCharacters(in: CharacterSet(charactersIn: ">).,;"))
                    let normalized = raw.contains("://") ? raw : "https://" + raw
                    if let url = URL(string: normalized) { return MeetingLink(url: url, service: service) }
                }
            }
        }
        return nil
    }
}

/// Upcoming events (today + tomorrow) from every calendar the user has.
@MainActor
@Observable
final class CalendarService {
    enum Access {
        case notDetermined, granted, denied
    }

    private(set) var access: Access = .notDetermined
    private(set) var events: [CalendarEvent] = []

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?

    func start() {
        updateAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    func stop() {
        timer?.invalidate()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func requestAccess() {
        NSApp.activate()
        Task {
            _ = try? await store.requestFullAccessToEvents()
            updateAccess()
            reload()
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The next timed event that hasn't ended yet.
    func nextEvent(after date: Date = Date()) -> CalendarEvent? {
        events.first { !$0.isAllDay && $0.end > date }
    }

    private func updateAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .notDetermined
        default: access = .denied
        }
    }

    func reload() {
        updateAccess()
        guard access == .granted else {
            events = []
            return
        }
        let calendar = Calendar.current
        let now = Date()
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 2, to: start) else { return }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now && $0.status != .canceled }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map { event in
                CalendarEvent(
                    id: (event.eventIdentifier ?? UUID().uuidString) + "\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Untitled",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    color: Color(cgColor: event.calendar.cgColor),
                    location: event.location,
                    meeting: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes])
                )
            }
    }
}
