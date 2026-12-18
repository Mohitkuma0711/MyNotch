import SwiftUI

/// Owns every long-lived service. Views receive them through the SwiftUI environment.
@MainActor
final class AppServices {
    let settings: AppSettings
    let screens = ScreenManager()
    let nowPlaying = NowPlayingService()
    weak var coordinator: NotchCoordinator?

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        nowPlaying.start()
    }

    func stop() {
        nowPlaying.stop()
    }
}

extension View {
    @MainActor
    func injectServices(_ services: AppServices) -> some View {
        self
            .environment(services.settings)
            .environment(services.nowPlaying)
    }
}
