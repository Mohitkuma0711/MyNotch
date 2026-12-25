import AppKit

/// Tracks which displays are showing a full-screen app, so islands can hide there.
/// Uses window bounds from CGWindowList (no Screen Recording permission needed for bounds).
@MainActor
@Observable
final class FullscreenMonitor {
    /// Display UUIDs (as in `DisplayInfo.id`) currently covered by a full-screen window.
    private(set) var fullscreenDisplays: Set<String> = []

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var recheck: Task<Void, Never>?
    @ObservationIgnored private var poll: Timer?

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleCheck() }
            })
        }
        // Entering full screen inside the same app doesn't post a notification; a slow poll catches it.
        poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        check()
    }

    func stop() {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        poll?.invalidate()
        poll = nil
        recheck?.cancel()
        if !fullscreenDisplays.isEmpty { fullscreenDisplays = [] }
    }

    /// Check now and again after the full-screen animation settles.
    private func scheduleCheck() {
        check()
        recheck?.cancel()
        recheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.check()
        }
    }

    private func check() {
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else {
            update([])
            return
        }
        var covered: Set<String> = []
        for screen in NSScreen.screens {
            guard let id = screen.displayID, let uuid = screen.displayUUID else { continue }
            let bounds = CGDisplayBounds(id)
            let isFull = windows.contains { info in
                guard (info[kCGWindowOwnerPID as String] as? pid_t) == front,
                      (info[kCGWindowLayer as String] as? Int) == 0,
                      let dict = info[kCGWindowBounds as String] as? NSDictionary,
                      let rect = CGRect(dictionaryRepresentation: dict) else { return false }
                return abs(rect.minX - bounds.minX) < 1 && abs(rect.minY - bounds.minY) < 1
                    && abs(rect.width - bounds.width) < 1 && abs(rect.height - bounds.height) < 1
            }
            if isFull { covered.insert(uuid) }
        }
        update(covered)
    }

    private func update(_ covered: Set<String>) {
        if covered != fullscreenDisplays { fullscreenDisplays = covered }
    }
}
