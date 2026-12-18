import AppKit
import SwiftUI

struct TodoItem: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var done: Bool
    let created: Date
}

/// Pomodoro cycle (focus → short break ×3 → long break) plus a small to-do list.
/// Both persist as JSON in Application Support.
@MainActor
@Observable
final class FocusService {
    enum Phase: String, Codable {
        case focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .focus: "Focus"
            case .shortBreak: "Short Break"
            case .longBreak: "Long Break"
            }
        }

        var tint: Color {
            switch self {
            case .focus: Color(red: 1.0, green: 0.42, blue: 0.36)
            case .shortBreak: .mint
            case .longBreak: .cyan
            }
        }

        var symbol: String {
            self == .focus ? "brain.head.profile" : "cup.and.saucer.fill"
        }
    }

    private struct State: Codable {
        var completedToday: Int
        var day: Date
        var todos: [TodoItem]
    }

    private(set) var phase: Phase = .focus
    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?
    private(set) var completedToday = 0
    private(set) var todos: [TodoItem] = []

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let activities: ActivityCenter
    @ObservationIgnored private var tick: Timer?
    @ObservationIgnored private static let stateURL = AppPaths.file("focus.json")

    init(settings: AppSettings, activities: ActivityCenter) {
        self.settings = settings
        self.activities = activities
        if let state = JSONStore.load(State.self, from: Self.stateURL) {
            todos = state.todos
            completedToday = Calendar.current.isDateInToday(state.day) ? state.completedToday : 0
        }
    }

    // MARK: Timer

    var isRunning: Bool { endDate != nil }
    var isActive: Bool { endDate != nil || pausedRemaining != nil }

    var phaseDuration: TimeInterval {
        let minutes: Int
        switch phase {
        case .focus: minutes = settings.focusMinutes
        case .shortBreak: minutes = settings.shortBreakMinutes
        case .longBreak: minutes = settings.longBreakMinutes
        }
        return TimeInterval(max(1, minutes) * 60)
    }

    func remaining(at date: Date = Date()) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        if let endDate { return max(0, endDate.timeIntervalSince(date)) }
        return phaseDuration
    }

    func progress(at date: Date = Date()) -> Double {
        1 - remaining(at: date) / phaseDuration
    }

    func startOrPause() {
        if isRunning {
            pausedRemaining = remaining()
            endDate = nil
            tick?.invalidate()
        } else {
            endDate = Date().addingTimeInterval(pausedRemaining ?? phaseDuration)
            pausedRemaining = nil
            schedule()
        }
    }

    func reset() {
        tick?.invalidate()
        endDate = nil
        pausedRemaining = nil
    }

    func skip() {
        reset()
        advance(completedFocus: false)
    }

    private func schedule() {
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private func check() {
        guard let endDate, endDate <= Date() else { return }
        let finished = phase
        reset()
        NSSound(named: NSSound.Name(finished == .focus ? "Hero" : "Glass"))?.play()
        activities.post(.timerDone(title: finished == .focus ? "Focus done" : "Break over"), duration: 5)
        advance(completedFocus: finished == .focus)
    }

    private func advance(completedFocus: Bool) {
        if phase == .focus {
            if completedFocus { completedToday += 1 }
            phase = completedToday > 0 && completedToday % 4 == 0 && completedFocus ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
        save()
    }

    // MARK: To-dos

    func addTodo(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        todos.append(TodoItem(id: UUID(), title: trimmed, done: false, created: Date()))
        save()
    }

    func toggle(_ item: TodoItem) {
        guard let index = todos.firstIndex(where: { $0.id == item.id }) else { return }
        todos[index].done.toggle()
        if todos[index].done { Haptics.tap() }
        save()
    }

    func delete(_ item: TodoItem) {
        todos.removeAll { $0.id == item.id }
        save()
    }

    func clearCompleted() {
        todos.removeAll(where: \.done)
        save()
    }

    private func save() {
        JSONStore.save(State(completedToday: completedToday, day: Date(), todos: todos), to: Self.stateURL)
    }
}
