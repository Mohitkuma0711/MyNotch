import AppKit
import SwiftUI

/// One panel + model + interaction for one display.
@MainActor
final class NotchWindowController {
    let model: IslandModel
    private let panel = NotchPanel()
    private let interaction: IslandInteraction

    init(display: DisplayInfo, services: AppServices) {
        model = IslandModel(display: display)
        interaction = IslandInteraction(model: model, settings: services.settings, nowPlaying: services.nowPlaying)

        let hosting = NSHostingView(rootView: IslandRootView(model: model).injectServices(services))
        hosting.sizingOptions = []
        panel.contentView = hosting

        model.onStateChange = { [weak self] in self?.stateChanged() }
        reposition()
        panel.orderFrontRegardless()
    }

    func toggleFromKeyboard() {
        interaction.toggleFromKeyboard()
    }

    /// Hide while a full-screen app covers this display.
    func setHidden(_ hidden: Bool) {
        guard interaction.isSuspended != hidden else { return }
        interaction.isSuspended = hidden
        if hidden {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func update(display: DisplayInfo) {
        model.display = display
        reposition()
    }

    func tearDown() {
        interaction.invalidate()
        model.onStateChange = nil
        panel.orderOut(nil)
        panel.close()
    }

    private func reposition() {
        let size = IslandModel.windowSize
        let frame = model.display.frame
        panel.setFrame(
            CGRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height),
            display: true
        )
    }

    private func stateChanged() {
        panel.allowsKey = model.isOpen
        // Hand keyboard focus back to the previous app when the island closes.
        if !model.isOpen, panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }
}
