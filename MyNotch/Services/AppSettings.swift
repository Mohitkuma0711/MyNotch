import Foundation
import Observation

enum IslandTab: String, CaseIterable, Codable, Identifiable {
    case home, tray, calendar, launcher, notes, prompter, claude, clipboard, focus, mirror

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .tray: "Tray"
        case .calendar: "Calendar"
        case .launcher: "Launcher"
        case .notes: "Notes"
        case .prompter: "Prompter"
        case .claude: "Claude Usage"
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
        case .launcher: "square.grid.2x2.fill"
        case .notes: "note.text"
        case .prompter: "text.alignleft"
        case .claude: "chart.bar.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .focus: "timer"
        case .mirror: "person.crop.square"
        }
    }
}

/// Global keyboard shortcut that opens or closes the island.
enum HotKeyPreset: String, CaseIterable, Identifiable {
    case off, controlOptionN, controlOptionSpace, optionCommandN, controlOptionCommandN
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "None"
        case .controlOptionN: "⌃⌥N"
        case .controlOptionSpace: "⌃⌥Space"
        case .optionCommandN: "⌥⌘N"
        case .controlOptionCommandN: "⌃⌥⌘N"
        }
    }
}

enum TemperatureUnit: String, CaseIterable, Identifiable {
    case celsius, fahrenheit
    var id: String { rawValue }
    var title: String { self == .celsius ? "°C" : "°F" }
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
    var swipeGestures: Bool { didSet { defaults.set(swipeGestures, forKey: "swipeGestures") } }
    var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: "hapticsEnabled") } }
    var showInDock: Bool { didSet { defaults.set(showInDock, forKey: "showInDock") } }
    var style: IslandStyle { didSet { defaults.set(style.rawValue, forKey: "style") } }
    var placement: DisplayPlacement { didSet { defaults.set(placement.rawValue, forKey: "placement") } }
    var enabledTabs: [IslandTab] { didSet { defaults.set(enabledTabs.map(\.rawValue), forKey: "enabledTabs") } }
    /// User's tab order (every tab, enabled or not).
    var tabOrder: [IslandTab] { didSet { defaults.set(tabOrder.map(\.rawValue), forKey: "tabOrder") } }

    var showMusicWhenClosed: Bool { didSet { defaults.set(showMusicWhenClosed, forKey: "showMusicWhenClosed") } }
    var trayRetentionHours: Double { didSet { defaults.set(trayRetentionHours, forKey: "trayRetentionHours") } }
    var batteryActivities: Bool { didSet { defaults.set(batteryActivities, forKey: "batteryActivities") } }
    var headphoneActivities: Bool { didSet { defaults.set(headphoneActivities, forKey: "headphoneActivities") } }
    var clipboardEnabled: Bool { didSet { defaults.set(clipboardEnabled, forKey: "clipboardEnabled") } }
    var approvalsEnabled: Bool { didSet { defaults.set(approvalsEnabled, forKey: "approvalsEnabled") } }
    var openWidth: Double { didSet { defaults.set(openWidth, forKey: "openWidth") } }
    var openHeight: Double { didSet { defaults.set(openHeight, forKey: "openHeight") } }
    var hideInFullscreen: Bool { didSet { defaults.set(hideInFullscreen, forKey: "hideInFullscreen") } }
    var hotKey: HotKeyPreset { didSet { defaults.set(hotKey.rawValue, forKey: "hotKey") } }
    var weatherEnabled: Bool { didSet { defaults.set(weatherEnabled, forKey: "weatherEnabled") } }
    var weatherCity: String { didSet { defaults.set(weatherCity, forKey: "weatherCity") } }
    var temperatureUnit: TemperatureUnit { didSet { defaults.set(temperatureUnit.rawValue, forKey: "temperatureUnit") } }
    var lyricsEnabled: Bool { didSet { defaults.set(lyricsEnabled, forKey: "lyricsEnabled") } }
    var volumeHUD: Bool { didSet { defaults.set(volumeHUD, forKey: "volumeHUD") } }
    var brightnessHUD: Bool { didSet { defaults.set(brightnessHUD, forKey: "brightnessHUD") } }
    var downloadActivities: Bool { didSet { defaults.set(downloadActivities, forKey: "downloadActivities") } }
    var shakeToOpen: Bool { didSet { defaults.set(shakeToOpen, forKey: "shakeToOpen") } }
    var focusMinutes: Int { didSet { defaults.set(focusMinutes, forKey: "focusMinutes") } }
    var shortBreakMinutes: Int { didSet { defaults.set(shortBreakMinutes, forKey: "shortBreakMinutes") } }
    var longBreakMinutes: Int { didSet { defaults.set(longBreakMinutes, forKey: "longBreakMinutes") } }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "hoverDelay": 0.15,
            "closeDelay": 0.3,
            "openOnHover": true,
            "swipeGestures": true,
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
            "openWidth": 640.0,
            "openHeight": 190.0,
            "hideInFullscreen": false,
            "hotKey": HotKeyPreset.controlOptionN.rawValue,
            "weatherEnabled": true,
            "weatherCity": "",
            "temperatureUnit": (Locale.current.measurementSystem == .us ? TemperatureUnit.fahrenheit : .celsius).rawValue,
            "lyricsEnabled": true,
            "volumeHUD": true,
            "brightnessHUD": true,
            "downloadActivities": false,
            "shakeToOpen": true,
            "focusMinutes": 25,
            "shortBreakMinutes": 5,
            "longBreakMinutes": 15,
        ])
        hoverDelay = max(0.05, d.double(forKey: "hoverDelay"))
        closeDelay = max(0.15, d.double(forKey: "closeDelay"))
        openOnHover = d.bool(forKey: "openOnHover")
        swipeGestures = d.bool(forKey: "swipeGestures")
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
        var order = (d.stringArray(forKey: "tabOrder") ?? []).compactMap(IslandTab.init(rawValue:))
        // New tabs go where they sit in the default order.
        for tab in IslandTab.allCases where !order.contains(tab) {
            let defaultIndex = IslandTab.allCases.firstIndex(of: tab)!
            let before = IslandTab.allCases[..<defaultIndex].last { order.contains($0) }
            let insertAt = before.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            order.insert(tab, at: insertAt)
        }
        tabOrder = order
        showMusicWhenClosed = d.bool(forKey: "showMusicWhenClosed")
        trayRetentionHours = d.double(forKey: "trayRetentionHours")
        batteryActivities = d.bool(forKey: "batteryActivities")
        headphoneActivities = d.bool(forKey: "headphoneActivities")
        clipboardEnabled = d.bool(forKey: "clipboardEnabled")
        approvalsEnabled = d.bool(forKey: "approvalsEnabled")
        openWidth = min(max(d.double(forKey: "openWidth"), 560), 720)
        openHeight = min(max(d.double(forKey: "openHeight"), 170), 260)
        hideInFullscreen = d.bool(forKey: "hideInFullscreen")
        hotKey = HotKeyPreset(rawValue: d.string(forKey: "hotKey") ?? "") ?? .controlOptionN
        weatherEnabled = d.bool(forKey: "weatherEnabled")
        weatherCity = d.string(forKey: "weatherCity") ?? ""
        temperatureUnit = TemperatureUnit(rawValue: d.string(forKey: "temperatureUnit") ?? "") ?? .celsius
        lyricsEnabled = d.bool(forKey: "lyricsEnabled")
        volumeHUD = d.bool(forKey: "volumeHUD")
        brightnessHUD = d.bool(forKey: "brightnessHUD")
        downloadActivities = d.bool(forKey: "downloadActivities")
        shakeToOpen = d.bool(forKey: "shakeToOpen")
        focusMinutes = d.integer(forKey: "focusMinutes")
        shortBreakMinutes = d.integer(forKey: "shortBreakMinutes")
        longBreakMinutes = d.integer(forKey: "longBreakMinutes")
    }

    /// Tabs in the user's order, filtered to the enabled ones.
    var visibleTabs: [IslandTab] {
        let tabs = tabOrder.filter { enabledTabs.contains($0) }
        return tabs.isEmpty ? [.home] : tabs
    }

    func setTab(_ tab: IslandTab, enabled: Bool) {
        var set = Set(enabledTabs)
        if enabled { set.insert(tab) } else { set.remove(tab) }
        if set.isEmpty { set.insert(.home) }
        enabledTabs = IslandTab.allCases.filter { set.contains($0) }
    }

    func moveTab(_ tab: IslandTab, by offset: Int) {
        guard let index = tabOrder.firstIndex(of: tab) else { return }
        let target = index + offset
        guard tabOrder.indices.contains(target) else { return }
        tabOrder.swapAt(index, target)
    }

    func resetTabOrder() {
        tabOrder = IslandTab.allCases
    }
}
