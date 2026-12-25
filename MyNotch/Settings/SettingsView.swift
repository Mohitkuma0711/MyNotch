import AppKit
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            TabsSettings()
                .tabItem { Label("Tabs", systemImage: "square.grid.2x2") }
            FeatureSettings()
                .tabItem { Label("Features", systemImage: "sparkles") }
            ClaudeCodeSettings()
                .tabItem { Label("Claude Code", systemImage: "terminal") }
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 560, height: 500)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(AppSettings.self) private var settings
    @State private var login = LaunchAtLogin()

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(get: { login.isEnabled }, set: { login.set($0) }))
                Toggle("Show in Dock", isOn: $settings.showInDock)
                if !settings.showInDock {
                    Text("Menu-bar-only: MyNotch won't appear in the Dock, ⌘-Tab or Force Quit. Quit it from the menu bar icon.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if login.needsApproval {
                    HStack {
                        Text("Allow MyNotch in Login Items to finish.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items") { login.openLoginItemsSettings() }
                    }
                }
                if let error = login.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Island") {
                Picker("Show on", selection: $settings.placement) {
                    ForEach(DisplayPlacement.allCases) { Text($0.title).tag($0) }
                }
                Picker("Style", selection: $settings.style) {
                    ForEach(IslandStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Haptic feedback", isOn: $settings.hapticsEnabled)
                Toggle("Hide when an app is full screen", isOn: $settings.hideInFullscreen)
                Picker("Open/close shortcut", selection: $settings.hotKey) {
                    ForEach(HotKeyPreset.allCases) { Text($0.title).tag($0) }
                }
            }
            Section {
                LabeledContent("Width") {
                    HStack {
                        Slider(value: $settings.openWidth, in: 560...720, step: 10)
                        Text("\(Int(settings.openWidth)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                LabeledContent("Height") {
                    HStack {
                        Slider(value: $settings.openHeight, in: 170...260, step: 5)
                        Text("\(Int(settings.openHeight)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                Button("Reset Size") {
                    settings.openWidth = 640
                    settings.openHeight = 190
                }
            } header: {
                Text("Open island size")
            }
            Section("Hover") {
                Toggle("Open on hover", isOn: $settings.openOnHover)
                LabeledContent("Open after") {
                    HStack {
                        Slider(value: $settings.hoverDelay, in: 0.05...1, step: 0.05)
                        Text("\(settings.hoverDelay, format: .number.precision(.fractionLength(2))) s")
                            .monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                .disabled(!settings.openOnHover)
                LabeledContent("Close after leaving") {
                    HStack {
                        Slider(value: $settings.closeDelay, in: 0.15...2, step: 0.05)
                        Text("\(settings.closeDelay, format: .number.precision(.fractionLength(2))) s")
                            .monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
            }
            Section {
                Toggle("Trackpad swipe gestures", isOn: $settings.swipeGestures)
                Toggle("Shake a dragged file to open the tray", isOn: $settings.shakeToOpen)
            } header: {
                Text("Gestures")
            } footer: {
                Text("Two-finger swipe down on the notch to open it, up on the open island's top bar to close it. Swipe left or right on the closed notch to skip to the next or previous track. While dragging files, shake the pointer left and right to pop the tray open.")
            }
        }
        .formStyle(.grouped)
        .onAppear { login.refresh() }
    }
}

// MARK: - Tabs

private struct TabsSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Form {
            Section {
                ForEach(settings.tabOrder) { tab in
                    HStack {
                        Toggle(isOn: Binding(
                            get: { settings.enabledTabs.contains(tab) },
                            set: { settings.setTab(tab, enabled: $0) }
                        )) {
                            Label(tab.title, systemImage: tab.symbol)
                        }
                        Button { settings.moveTab(tab, by: -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(settings.tabOrder.first == tab)
                        Button { settings.moveTab(tab, by: 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(settings.tabOrder.last == tab)
                    }
                    .buttonStyle(.borderless)
                }
                Button("Reset Order") { settings.resetTabOrder() }
            } header: {
                Text("Tabs in the open island")
            } footer: {
                Text("Use the arrows to reorder. Tabs fill the left side of the camera first, then the right. At least one tab always stays on.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Features

private struct FeatureSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NowPlayingService.self) private var player
    @Environment(CalendarService.self) private var calendar
    @Environment(WeatherService.self) private var weather

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Now Playing") {
                Toggle("Show artwork and meter while closed", isOn: $settings.showMusicWhenClosed)
                Toggle("Synced lyrics on Home", isOn: $settings.lyricsEnabled)
                LabeledContent("Source", value: player.backend.rawValue)
            }
            Section("File Tray") {
                Picker("Keep files", selection: $settings.trayRetentionHours) {
                    Text("1 hour").tag(1.0)
                    Text("1 day").tag(24.0)
                    Text("3 days").tag(72.0)
                    Text("1 week").tag(168.0)
                    Text("Until cleared").tag(0.0)
                }
                LabeledContent("Storage") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([TrayStore.storage]) }
                }
            }
            Section("Calendar") {
                LabeledContent("Access") {
                    switch calendar.access {
                    case .granted: Text("Allowed").foregroundStyle(.green)
                    case .notDetermined: Button("Allow Access") { calendar.requestAccess() }
                    case .denied: Button("Open Privacy Settings") { calendar.openPrivacySettings() }
                    }
                }
            }
            Section("Live Activities") {
                Toggle("Charging and low-battery alerts", isOn: $settings.batteryActivities)
                Toggle("AirPods / headphones connect alerts", isOn: $settings.headphoneActivities)
                Toggle("Volume changes", isOn: $settings.volumeHUD)
                Toggle("Brightness changes", isOn: $settings.brightnessHUD)
                Toggle("Browser download progress", isOn: $settings.downloadActivities)
                Text("Headphone alerts ask for Bluetooth permission the first time and show AirPods battery when macOS reports it. Download progress asks for access to your Downloads folder. macOS still shows its own volume and brightness pop-up too.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Weather") {
                Toggle("Show weather on Home", isOn: $settings.weatherEnabled)
                TextField("City", text: $settings.weatherCity, prompt: Text("Leave empty to use your location"))
                    .onSubmit { weather.refresh() }
                Picker("Units", selection: $settings.temperatureUnit) {
                    ForEach(TemperatureUnit.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack {
                    Text("Forecasts from Open-Meteo. Your location is rounded to about 1 km.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh") { weather.refresh() }
                }
            }
            .onChange(of: settings.temperatureUnit) { weather.refresh() }
            Section("Clipboard") {
                Toggle("Keep clipboard history (last \(ClipboardService.limit))", isOn: $settings.clipboardEnabled)
                Text("Items marked concealed by password managers are never stored. History is saved in Application Support.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Focus") {
                Stepper("Focus: \(settings.focusMinutes) min", value: $settings.focusMinutes, in: 5...90, step: 5)
                Stepper("Short break: \(settings.shortBreakMinutes) min", value: $settings.shortBreakMinutes, in: 1...30)
                Stepper("Long break: \(settings.longBreakMinutes) min", value: $settings.longBreakMinutes, in: 5...60, step: 5)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Claude Code

private struct ClaudeCodeSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ApprovalCenter.self) private var approvals
    @State private var installed = ClaudeHookInstaller.isInstalled
    @State private var message: String?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Answer Claude Code permission requests in the notch", isOn: $settings.approvalsEnabled)
                LabeledContent("Listener") {
                    Text(approvals.isListening ? "Running" : "Not running")
                        .foregroundStyle(approvals.isListening ? .green : .red)
                }
                LabeledContent("Pending requests", value: "\(approvals.pending.count)")
            } footer: {
                Text("When off, or when MyNotch isn't running, Claude Code shows its normal prompt.")
            }
            Section {
                LabeledContent("Hook in ~/.claude/settings.json") {
                    Text(installed ? "Installed" : "Not installed")
                        .foregroundStyle(installed ? .green : .secondary)
                }
                HStack {
                    Button(installed ? "Reinstall Hook" : "Install Hook") { run { try ClaudeHookInstaller.install() } }
                    Button("Remove Hook") { run { try ClaudeHookInstaller.uninstall() } }
                        .disabled(!installed)
                    Spacer()
                    Button("Copy JSON") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ClaudeHookInstaller.snippet, forType: .string)
                        message = "Hook JSON copied."
                    }
                }
                if let message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("PermissionRequest hook")
            } footer: {
                Text("The hook runs this app's binary (\(Bundle.main.bundlePath)). Move MyNotch to /Applications first, then install. A backup is saved as settings.json.mynotch-backup. Restart Claude Code sessions to pick up the change.")
            }
        }
        .formStyle(.grouped)
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            message = "Updated \(ClaudeHookInstaller.settingsURL.path)."
        } catch {
            message = "Couldn't update settings: \(error.localizedDescription)"
        }
        installed = ClaudeHookInstaller.isInstalled
    }
}

// MARK: - About

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.topthird.inset.filled")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
            Text("MyNotch").font(.title2.bold())
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                .foregroundStyle(.secondary)
            Text("An original notch utility. Thanks to the open-source projects that documented the way: boring.notch (study only), NotchDrop, DynamicNotchKit and MediaRemoteAdapter (BSD-3, bundled).")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
