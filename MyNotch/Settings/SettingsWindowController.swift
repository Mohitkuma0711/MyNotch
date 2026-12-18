import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    weak var services: AppServices?
    private var window: NSWindow?

    func show() {
        guard let services else { return }
        if window == nil {
            let controller = NSHostingController(rootView: SettingsView().injectServices(services))
            let window = NSWindow(contentViewController: controller)
            window.title = "MyNotch Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 520, height: 460))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
