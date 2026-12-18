import SwiftUI

/// Owns every long-lived service. Views receive them through the SwiftUI environment.
@MainActor
final class AppServices {
    let settings: AppSettings
    let screens = ScreenManager()
    let nowPlaying = NowPlayingService()
    let tray: TrayStore
    let calendar = CalendarService()
    let activities = ActivityCenter()
    let power: PowerService
    let timer: TimerService
    let headphones: HeadphoneMonitor
    let clipboard: ClipboardService
    let focus: FocusService
    let approvals: ApprovalCenter
    let mirror = MirrorService()
    weak var coordinator: NotchCoordinator?

    init(settings: AppSettings) {
        self.settings = settings
        tray = TrayStore(settings: settings)
        power = PowerService(activities: activities, settings: settings)
        timer = TimerService(activities: activities)
        headphones = HeadphoneMonitor(activities: activities)
        clipboard = ClipboardService(settings: settings)
        focus = FocusService(settings: settings, activities: activities)
        approvals = ApprovalCenter(settings: settings)
    }

    func start() {
        nowPlaying.start()
        tray.start()
        calendar.start()
        power.start()
        clipboard.start()
        approvals.onActiveChange = { [weak self] active in
            guard let model = self?.coordinator?.primaryModel else { return }
            if active {
                model.hold("approval")
                model.open()
            } else {
                model.release("approval")
            }
        }
        approvals.start()
        syncOptionalMonitors()
        observeChanges({ [weak self] in _ = self?.settings.headphoneActivities }) { [weak self] in
            self?.syncOptionalMonitors()
        }
    }

    func stop() {
        nowPlaying.stop()
        tray.stop()
        calendar.stop()
        power.stop()
        headphones.stop()
        clipboard.stop()
        approvals.stop()
        mirror.stop()
    }

    /// Start/stop services that are opt-in because they trigger permission prompts.
    private func syncOptionalMonitors() {
        if settings.headphoneActivities { headphones.start() } else { headphones.stop() }
    }
}

extension View {
    @MainActor
    func injectServices(_ services: AppServices) -> some View {
        self
            .environment(services.settings)
            .environment(services.nowPlaying)
            .environment(services.tray)
            .environment(services.calendar)
            .environment(services.activities)
            .environment(services.power)
            .environment(services.timer)
            .environment(services.clipboard)
            .environment(services.focus)
            .environment(services.approvals)
            .environment(services.mirror)
    }
}
