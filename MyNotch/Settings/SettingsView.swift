import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NowPlayingService.self) private var player

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Island") {
                Picker("Show on", selection: $settings.placement) {
                    ForEach(DisplayPlacement.allCases) { Text($0.title).tag($0) }
                }
                Picker("Style", selection: $settings.style) {
                    ForEach(IslandStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Open on hover", isOn: $settings.openOnHover)
                LabeledContent("Hover delay") {
                    Slider(value: $settings.hoverDelay, in: 0...1, step: 0.05)
                    Text(settings.hoverDelay, format: .number.precision(.fractionLength(2))).monospacedDigit().frame(width: 36)
                }
                Toggle("Haptic feedback", isOn: $settings.hapticsEnabled)
            }
            Section("File Tray") {
                Picker("Keep files", selection: $settings.trayRetentionHours) {
                    Text("1 hour").tag(1.0)
                    Text("1 day").tag(24.0)
                    Text("3 days").tag(72.0)
                    Text("1 week").tag(168.0)
                    Text("Until cleared").tag(0.0)
                }
                LabeledContent("Storage", value: TrayStore.storage.path)
                    .textSelection(.enabled)
            }
            Section("Live Activities") {
                Toggle("Charging and low-battery alerts", isOn: $settings.batteryActivities)
                Toggle("AirPods / headphones connect alerts", isOn: $settings.headphoneActivities)
                Text("Headphone alerts ask for Bluetooth permission the first time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Clipboard") {
                Toggle("Keep clipboard history (last \(ClipboardService.limit))", isOn: $settings.clipboardEnabled)
                Text("Passwords from apps that mark copies as concealed are never stored. History is saved in Application Support.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Focus") {
                Stepper("Focus: \(settings.focusMinutes) min", value: $settings.focusMinutes, in: 5...90, step: 5)
                Stepper("Short break: \(settings.shortBreakMinutes) min", value: $settings.shortBreakMinutes, in: 1...30)
                Stepper("Long break: \(settings.longBreakMinutes) min", value: $settings.longBreakMinutes, in: 5...60, step: 5)
            }
            Section("Now Playing") {
                Toggle("Show artwork and meter while closed", isOn: $settings.showMusicWhenClosed)
                LabeledContent("Source", value: player.backend.rawValue)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 360)
    }
}
