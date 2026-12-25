import AppKit

/// Creates, moves and destroys island windows as displays and settings change.
@MainActor
final class NotchCoordinator {
    private let services: AppServices
    private var controllers: [String: NotchWindowController] = [:]

    init(services: AppServices) {
        self.services = services
    }

    func start() {
        services.screens.onChange = { [weak self] _ in self?.rebuild() }
        observeChanges({ [weak self] in _ = self?.services.settings.placement }) { [weak self] in
            self?.rebuild()
        }
        services.hotKey.onPress = { [weak self] in self?.primaryController?.toggleFromKeyboard() }
        observeChanges({ [weak self] in _ = self?.services.settings.hotKey }) { [weak self] in
            guard let self else { return }
            self.services.hotKey.apply(self.services.settings.hotKey)
        }
        services.hotKey.apply(services.settings.hotKey)

        observeChanges({ [weak self] in
            _ = self?.services.settings.hideInFullscreen
        }) { [weak self] in self?.syncFullscreenMonitor() }
        observeChanges({ [weak self] in
            _ = self?.services.fullscreen.fullscreenDisplays
            _ = self?.services.approvals.pending.count
        }) { [weak self] in self?.applyFullscreenHiding() }
        rebuild()
        syncFullscreenMonitor()
    }

    private var primaryController: NotchWindowController? {
        targetDisplays().lazy.compactMap { self.controllers[$0.id] }.first
    }

    private func syncFullscreenMonitor() {
        if services.settings.hideInFullscreen {
            services.fullscreen.start()
        } else {
            services.fullscreen.stop()
        }
        applyFullscreenHiding()
    }

    private func applyFullscreenHiding() {
        let covered = services.settings.hideInFullscreen ? services.fullscreen.fullscreenDisplays : []
        let approvalWaiting = !services.approvals.pending.isEmpty
        for (id, controller) in controllers {
            controller.setHidden(covered.contains(id) && !approvalWaiting)
        }
    }

    var models: [IslandModel] {
        targetDisplays().compactMap { controllers[$0.id]?.model }
    }

    /// The island on the built-in/main display, used by the menu bar item.
    var primaryModel: IslandModel? { models.first }

    func rebuild() {
        let targets = targetDisplays()
        let ids = Set(targets.map(\.id))
        for (id, controller) in controllers where !ids.contains(id) {
            controller.tearDown()
            controllers[id] = nil
        }
        for display in targets {
            if let controller = controllers[display.id] {
                controller.update(display: display)
            } else {
                controllers[display.id] = NotchWindowController(display: display, services: services)
            }
        }
        applyFullscreenHiding()
    }

    private func targetDisplays() -> [DisplayInfo] {
        let all = services.screens.displays
        switch services.settings.placement {
        case .all:
            return all
        case .main:
            return Array(all.prefix(1))
        case .builtIn:
            if let builtIn = all.first(where: \.isBuiltin) { return [builtIn] }
            return Array(all.prefix(1))
        }
    }
}
