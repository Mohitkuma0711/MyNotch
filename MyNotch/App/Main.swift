import AppKit

@main
enum MyNotchMain {
    @MainActor
    static func main() {
        // Invoked by Claude Code as a hook: act as a tiny CLI and never start the UI.
        if CommandLine.arguments.contains(ClaudeHookClient.flag) {
            exit(ClaudeHookClient.run())
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // A regular app (Dock, ⌘-Tab, Force Quit) unless the user chose menu-bar-only.
        app.setActivationPolicy(AppSettings.shared.showInDock ? .regular : .accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
