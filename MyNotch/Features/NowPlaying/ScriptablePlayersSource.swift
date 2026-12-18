import AppKit

/// Fallback when the MediaRemote adapter isn't usable: Apple Music and Spotify broadcast
/// distributed notifications on every state change; details are fetched with AppleScript.
@MainActor
final class ScriptablePlayersSource {
    struct Snapshot {
        var bundleID: String
        var isPlaying: Bool
        var title: String
        var artist: String
        var album: String
        var duration: Double
        var position: Double
    }

    static let music = "com.apple.Music"
    static let spotify = "com.spotify.client"

    private let onSnapshot: (Snapshot) -> Void
    private let onArtwork: (NSImage?) -> Void
    private var observers: [NSObjectProtocol] = []
    private var lastArtworkKey = ""

    init(onSnapshot: @escaping (Snapshot) -> Void, onArtwork: @escaping (NSImage?) -> Void) {
        self.onSnapshot = onSnapshot
        self.onArtwork = onArtwork
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        for (name, bundleID) in [("com.apple.Music.playerInfo", Self.music), ("com.spotify.client.PlaybackStateChanged", Self.spotify)] {
            observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(bundleID) }
            })
        }
        refresh(Self.spotify)
        refresh(Self.music)
    }

    func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers.removeAll()
    }

    private func appName(_ bundleID: String) -> String {
        bundleID == Self.music ? "Music" : "Spotify"
    }

    func refresh(_ bundleID: String) {
        guard AppleScriptRunner.isRunning(bundleID) else { return }
        let app = appName(bundleID)
        let durationExpr = bundleID == Self.spotify ? "(duration of t) / 1000" : "duration of t"
        let source = """
        tell application "\(app)"
            if player state is stopped then return {"stopped"}
            set t to current track
            return {player state as string, name of t, artist of t, album of t, \(durationExpr), player position}
        end tell
        """
        AppleScriptRunner.run(source, map: { descriptor -> Snapshot? in
            guard descriptor.numberOfItems >= 6 else { return nil }
            return Snapshot(
                bundleID: bundleID,
                isPlaying: descriptor.atIndex(1)?.stringValue == "playing",
                title: descriptor.atIndex(2)?.stringValue ?? "",
                artist: descriptor.atIndex(3)?.stringValue ?? "",
                album: descriptor.atIndex(4)?.stringValue ?? "",
                duration: descriptor.atIndex(5)?.doubleValue ?? 0,
                position: descriptor.atIndex(6)?.doubleValue ?? 0
            )
        }, completion: { [weak self] snapshot in
            guard let self, let snapshot else { return }
            self.onSnapshot(snapshot)
            self.fetchArtwork(for: snapshot)
        })
    }

    private func fetchArtwork(for snapshot: Snapshot) {
        let key = "\(snapshot.bundleID)|\(snapshot.title)|\(snapshot.album)"
        guard key != lastArtworkKey else { return }
        lastArtworkKey = key
        if snapshot.bundleID == Self.music {
            AppleScriptRunner.run(
                "tell application \"Music\" to get raw data of artwork 1 of current track",
                map: { $0.data },
                completion: { [weak self] data in self?.onArtwork(data.flatMap(NSImage.init(data:))) }
            )
        } else {
            AppleScriptRunner.run(
                "tell application \"Spotify\" to get artwork url of current track",
                map: { $0.stringValue },
                completion: { [weak self] urlString in
                    guard let urlString, let url = URL(string: urlString) else {
                        self?.onArtwork(nil)
                        return
                    }
                    Task { [weak self] in
                        let data = try? await URLSession.shared.data(from: url).0
                        self?.onArtwork(data.flatMap(NSImage.init(data:)))
                    }
                }
            )
        }
    }

    // MARK: Transport fallbacks

    static func command(_ bundleID: String, _ verb: String) {
        guard AppleScriptRunner.isRunning(bundleID) else { return }
        let app = bundleID == music ? "Music" : "Spotify"
        AppleScriptRunner.runIgnoringResult("tell application \"\(app)\" to \(verb)")
    }
}
