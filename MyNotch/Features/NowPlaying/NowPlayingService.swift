import AppKit
import SwiftUI

/// What's playing, system-wide, plus transport controls.
@MainActor
@Observable
final class NowPlayingService {
    enum Backend: String {
        case detecting = "Detecting…"
        case mediaRemote = "System (MediaRemote adapter)"
        case scriptable = "Music & Spotify (AppleScript)"
    }

    private(set) var backend: Backend = .detecting
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var artwork: NSImage?
    private(set) var accent: Color = .white
    private(set) var isPlaying = false
    private(set) var duration: Double = 0
    private(set) var bundleID: String?
    /// Elapsed time as of `timestamp`; extrapolated with `rate` while playing.
    private(set) var elapsedAtTimestamp: Double = 0
    private(set) var timestamp = Date()
    private(set) var rate: Double = 1

    @ObservationIgnored private var adapter: MediaRemoteAdapterSource?
    @ObservationIgnored private var scriptable: ScriptablePlayersSource?
    @ObservationIgnored private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    var hasTrack: Bool { !title.isEmpty }

    var appIcon: NSImage? {
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    func elapsed(at date: Date) -> Double {
        let value = isPlaying ? elapsedAtTimestamp + rate * date.timeIntervalSince(timestamp) : elapsedAtTimestamp
        return duration > 0 ? min(max(0, value), duration) : max(0, value)
    }

    // MARK: Lifecycle

    func start() {
        // Debug escape hatches: force the AppleScript fallback, or skip Now Playing entirely.
        let environment = ProcessInfo.processInfo.environment
        if environment["MYNOTCH_DISABLE_NOW_PLAYING"] != nil { return }
        let adapterDisabled = environment["MYNOTCH_DISABLE_MEDIAREMOTE"] != nil
        Task {
            if !adapterDisabled, await MediaRemoteAdapterSource.checkSupported() {
                startAdapter()
            } else {
                startScriptable()
            }
        }
    }

    func stop() {
        adapter?.stop()
        scriptable?.stop()
    }

    private func startAdapter() {
        backend = .mediaRemote
        let adapter = MediaRemoteAdapterSource { [weak self] payload, isDiff in
            self?.apply(payload: payload, isDiff: isDiff)
        }
        self.adapter = adapter
        adapter.start()
    }

    private func startScriptable() {
        backend = .scriptable
        let source = ScriptablePlayersSource(
            onSnapshot: { [weak self] in self?.apply(snapshot: $0) },
            onArtwork: { [weak self] in self?.setArtwork($0) }
        )
        scriptable = source
        source.start()
    }

    // MARK: Controls

    func togglePlayPause() {
        if backend == .scriptable, let bundleID {
            ScriptablePlayersSource.command(bundleID, "playpause")
        } else {
            MediaRemoteCommands.send(.togglePlayPause)
        }
        // Optimistic UI; the next update corrects it.
        freezeElapsed()
        isPlaying.toggle()
    }

    func nextTrack() {
        if backend == .scriptable, let bundleID {
            ScriptablePlayersSource.command(bundleID, "next track")
        } else {
            MediaRemoteCommands.send(.nextTrack)
        }
    }

    func previousTrack() {
        if backend == .scriptable, let bundleID {
            ScriptablePlayersSource.command(bundleID, "previous track")
        } else {
            MediaRemoteCommands.send(.previousTrack)
        }
    }

    func seek(to seconds: Double) {
        if backend == .scriptable, let bundleID {
            ScriptablePlayersSource.command(bundleID, "set player position to \(seconds)")
        } else {
            MediaRemoteCommands.seek(to: seconds)
        }
        elapsedAtTimestamp = seconds
        timestamp = Date()
    }

    func openPlayerApp() {
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Updates

    private func freezeElapsed() {
        elapsedAtTimestamp = elapsed(at: Date())
        timestamp = Date()
    }

    private func apply(payload: [String: Any], isDiff: Bool) {
        if !isDiff {
            title = ""; artist = ""; album = ""; duration = 0
            elapsedAtTimestamp = 0; timestamp = Date(); rate = 1
            isPlaying = false; bundleID = nil
            setArtwork(nil)
        }
        if let v = payload["title"] as? String { title = v }
        if let v = payload["artist"] as? String { artist = v }
        if let v = payload["album"] as? String { album = v }
        if let v = payload["duration"] as? Double { duration = v }
        if let v = payload["playbackRate"] as? Double, v > 0 { rate = v }
        if let v = (payload["parentApplicationBundleIdentifier"] ?? payload["bundleIdentifier"]) as? String { bundleID = v }

        let elapsed = payload["elapsedTime"] as? Double
        let playing = payload["playing"] as? Bool
        if let elapsed {
            elapsedAtTimestamp = elapsed
            if let stamp = payload["timestamp"] as? String,
               let date = isoFormatter.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp) {
                timestamp = date
            } else {
                timestamp = Date()
            }
        } else if let playing, playing != isPlaying {
            freezeElapsed()
        }
        if let playing { isPlaying = playing }

        if let base64 = payload["artworkData"] as? String {
            let data = Data(base64Encoded: base64.trimmingCharacters(in: .whitespacesAndNewlines))
            setArtwork(data.flatMap(NSImage.init(data:)))
        }
    }

    private func apply(snapshot: ScriptablePlayersSource.Snapshot) {
        // Prefer whichever player is actually playing.
        if !snapshot.isPlaying, isPlaying, let bundleID, bundleID != snapshot.bundleID { return }
        if snapshot.bundleID != bundleID || snapshot.title != title { setArtwork(nil) }
        bundleID = snapshot.bundleID
        title = snapshot.title
        artist = snapshot.artist
        album = snapshot.album
        duration = snapshot.duration
        elapsedAtTimestamp = snapshot.position
        timestamp = Date()
        rate = 1
        isPlaying = snapshot.isPlaying
    }

    private func setArtwork(_ image: NSImage?) {
        artwork = image
        accent = image.map { Color(nsColor: $0.vibrantAverageColor) } ?? .white
    }
}
