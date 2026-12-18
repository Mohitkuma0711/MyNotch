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
            }
            Section("Hover") {
                Toggle("Open on hover", isOn: $settings.openOnHover)
                LabeledContent("Open after") {
                    HStack {
                        Slider(value: $settings.hoverDelay, in: 0...1, step: 0.05)
                        Text("\(settings.hoverDelay, format: .number.precision(.fractionLength(2))) s")
                            .monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                .disabled(!settings.openOnHover)
                LabeledContent("Close after leaving") {
                    HStack {
                        Slider(value: $settings.closeDelay, in: 0...2, step: 0.05)
                        Text("\(settings.closeDelay, format: .number.precision(.fractionLength(2))) s")
                            .monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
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
                ForEach(IslandTab.allCases) { tab in
                    Toggle(isOn: Binding(
                        get: { settings.enabledTabs.contains(tab) },
                        set: { settings.setTab(tab, enabled: $0) }
                    )) {
                        Label(tab.title, systemImage: tab.symbol)
                    }
                }
            } header: {
                Text("Tabs in the open island")
            } footer: {
                Text("At least one tab always stays on.")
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

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Now Playing") {
                Toggle("Show artwork and meter while closed", isOn: $settings.showMusicWhenClosed)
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
                Text("Headphone alerts ask for Bluetooth permission the first time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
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
