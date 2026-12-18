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
            Section("Now Playing") {
                Toggle("Show artwork and meter while closed", isOn: $settings.showMusicWhenClosed)
                LabeledContent("Source", value: player.backend.rawValue)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 360)
    }
}
