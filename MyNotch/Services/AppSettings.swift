import Foundation
import Observation

enum IslandTab: String, CaseIterable, Codable, Identifiable {
    case home, tray, calendar, clipboard, focus, mirror

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .tray: "Tray"
        case .calendar: "Calendar"
        case .clipboard: "Clipboard"
        case .focus: "Focus"
        case .mirror: "Mirror"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .tray: "tray.full.fill"
        case .calendar: "calendar"
        case .clipboard: "doc.on.clipboard.fill"
        case .focus: "timer"
        case .mirror: "person.crop.square"
        }
    }
}

enum IslandStyle: String, CaseIterable, Identifiable {
    case black, glass
    var id: String { rawValue }
    var title: String { self == .black ? "Black" : "Glass" }
}

enum DisplayPlacement: String, CaseIterable, Identifiable {
    case builtIn, main, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .builtIn: "Built-in display (notch)"
        case .main: "Main display"
        case .all: "All displays"
        }
    }
}

/// User preferences, persisted to UserDefaults.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    @ObservationIgnored private let defaults = UserDefaults.standard

    var hoverDelay: Double { didSet { defaults.set(hoverDelay, forKey: "hoverDelay") } }
    var closeDelay: Double { didSet { defaults.set(closeDelay, forKey: "closeDelay") } }
    var openOnHover: Bool { didSet { defaults.set(openOnHover, forKey: "openOnHover") } }
    var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: "hapticsEnabled") } }
    var showInDock: Bool { didSet { defaults.set(showInDock, forKey: "showInDock") } }
    var style: IslandStyle { didSet { defaults.set(style.rawValue, forKey: "style") } }
    var placement: DisplayPlacement { didSet { defaults.set(placement.rawValue, forKey: "placement") } }
    var enabledTabs: [IslandTab] { didSet { defaults.set(enabledTabs.map(\.rawValue), forKey: "enabledTabs") } }

    var showMusicWhenClosed: Bool { didSet { defaults.set(showMusicWhenClosed, forKey: "showMusicWhenClosed") } }
    var trayRetentionHours: Double { didSet { defaults.set(trayRetentionHours, forKey: "trayRetentionHours") } }
    var batteryActivities: Bool { didSet { defaults.set(batteryActivities, forKey: "batteryActivities") } }
    var headphoneActivities: Bool { didSet { defaults.set(headphoneActivities, forKey: "headphoneActivities") } }
    var clipboardEnabled: Bool { didSet { defaults.set(clipboardEnabled, forKey: "clipboardEnabled") } }
    var approvalsEnabled: Bool { didSet { defaults.set(approvalsEnabled, forKey: "approvalsEnabled") } }
    var focusMinutes: Int { didSet { defaults.set(focusMinutes, forKey: "focusMinutes") } }
    var shortBreakMinutes: Int { didSet { defaults.set(shortBreakMinutes, forKey: "shortBreakMinutes") } }
    var longBreakMinutes: Int { didSet { defaults.set(longBreakMinutes, forKey: "longBreakMinutes") } }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "hoverDelay": 0.15,
            "closeDelay": 0.3,
            "openOnHover": true,
            "hapticsEnabled": true,
            "showInDock": true,
            "style": IslandStyle.black.rawValue,
            "placement": DisplayPlacement.builtIn.rawValue,
            "enabledTabs": IslandTab.allCases.map(\.rawValue),
            "showMusicWhenClosed": true,
            "trayRetentionHours": 24.0,
            "batteryActivities": true,
            "headphoneActivities": false,
            "clipboardEnabled": true,
            "approvalsEnabled": true,
            "focusMinutes": 25,
            "shortBreakMinutes": 5,
            "longBreakMinutes": 15,
        ])
        hoverDelay = d.double(forKey: "hoverDelay")
        closeDelay = d.double(forKey: "closeDelay")
        openOnHover = d.bool(forKey: "openOnHover")
        hapticsEnabled = d.bool(forKey: "hapticsEnabled")
        showInDock = d.bool(forKey: "showInDock")
        style = IslandStyle(rawValue: d.string(forKey: "style") ?? "") ?? .black
        placement = DisplayPlacement(rawValue: d.string(forKey: "placement") ?? "") ?? .builtIn
        var tabs = (d.stringArray(forKey: "enabledTabs") ?? []).compactMap(IslandTab.init(rawValue:))
        // Tabs added in newer versions start enabled for existing users.
        let known = Set((d.stringArray(forKey: "knownTabs") ?? IslandTab.allCases.map(\.rawValue)).compactMap(IslandTab.init(rawValue:)))
        if d.stringArray(forKey: "knownTabs") == nil, d.object(forKey: "enabledTabs") != nil {
            // First run of a version that tracks known tabs: everything except Mirror existed before.
            tabs += IslandTab.allCases.filter { $0 == .mirror && !tabs.contains($0) }
        } else {
            tabs += IslandTab.allCases.filter { !known.contains($0) && !tabs.contains($0) }
        }
        d.set(IslandTab.allCases.map(\.rawValue), forKey: "knownTabs")
        enabledTabs = tabs.isEmpty ? [.home] : tabs
        showMusicWhenClosed = d.bool(forKey: "showMusicWhenClosed")
        trayRetentionHours = d.double(forKey: "trayRetentionHours")
        batteryActivities = d.bool(forKey: "batteryActivities")
        headphoneActivities = d.bool(forKey: "headphoneActivities")
        clipboardEnabled = d.bool(forKey: "clipboardEnabled")
        approvalsEnabled = d.bool(forKey: "approvalsEnabled")
        focusMinutes = d.integer(forKey: "focusMinutes")
        shortBreakMinutes = d.integer(forKey: "shortBreakMinutes")
        longBreakMinutes = d.integer(forKey: "longBreakMinutes")
    }

    /// Tabs in canonical order, filtered to the enabled ones.
    var visibleTabs: [IslandTab] {
        let tabs = IslandTab.allCases.filter { enabledTabs.contains($0) }
        return tabs.isEmpty ? [.home] : tabs
    }

    func setTab(_ tab: IslandTab, enabled: Bool) {
        var set = Set(enabledTabs)
        if enabled { set.insert(tab) } else { set.remove(tab) }
        if set.isEmpty { set.insert(.home) }
        enabledTabs = IslandTab.allCases.filter { set.contains($0) }
    }
}
