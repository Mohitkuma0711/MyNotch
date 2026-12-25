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
    let launcher = LauncherStore()
    let fullscreen = FullscreenMonitor()
    let notes = NotesStore()
    let prompter = PrompterStore()
    let claudeUsage = ClaudeUsageService()
    let levels: LevelHUDService
    let weather: WeatherService
    let lyrics: LyricsService
    let downloads: DownloadMonitor
    let hotKey = HotKeyService()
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
        levels = LevelHUDService(settings: settings)
        weather = WeatherService(settings: settings)
        lyrics = LyricsService(player: nowPlaying, settings: settings)
        downloads = DownloadMonitor(activities: activities)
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
        lyrics.start()
        syncOptionalMonitors()
        observeChanges({ [weak self] in
            _ = self?.settings.headphoneActivities
            _ = self?.settings.volumeHUD
            _ = self?.settings.brightnessHUD
            _ = self?.settings.downloadActivities
            _ = self?.settings.weatherEnabled
        }) { [weak self] in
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
        levels.stop()
        downloads.stop()
        weather.stop()
        mirror.stop()
        notes.saveNow()
        fullscreen.stop()
        hotKey.unregister()
    }

    /// Start/stop services that are opt-in because they trigger permission prompts.
    private func syncOptionalMonitors() {
        if settings.headphoneActivities { headphones.start() } else { headphones.stop() }
        // Restart so turning volume or brightness on/off individually takes effect.
        levels.stop()
        if settings.volumeHUD || settings.brightnessHUD { levels.start() }
        if settings.downloadActivities { downloads.start() } else { downloads.stop() }
        if settings.weatherEnabled { weather.start() } else { weather.stop() }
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
            .environment(services.launcher)
            .environment(services.notes)
            .environment(services.prompter)
            .environment(services.claudeUsage)
            .environment(services.levels)
            .environment(services.weather)
            .environment(services.lyrics)
            .environment(services.downloads)
    }
}
