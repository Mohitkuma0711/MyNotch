import SwiftUI

/// Owns every long-lived service. Views receive them through the SwiftUI environment.
@MainActor
final class AppServices {
    let settings: AppSettings
    let screens = ScreenManager()
    let nowPlaying = NowPlayingService()
    let tray: TrayStore
    let calendar = CalendarService()
    weak var coordinator: NotchCoordinator?

    init(settings: AppSettings) {
        self.settings = settings
        tray = TrayStore(settings: settings)
    }

    func start() {
        nowPlaying.start()
        tray.start()
        calendar.start()
    }

    func stop() {
        nowPlaying.stop()
        tray.stop()
        calendar.stop()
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
    }
}
