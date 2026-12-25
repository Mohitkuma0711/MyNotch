import SwiftUI

/// Time-synced lyrics for the current track from LRCLIB (lrclib.net, free and open, no key).
/// Only the track title, artist, album and duration are sent.
@MainActor
@Observable
final class LyricsService {
    struct Line: Equatable {
        let time: Double
        let text: String
    }

    enum State: Equatable {
        case idle, loading, synced, plainOnly, notFound
    }

    private(set) var lines: [Line] = []
    private(set) var state: State = .idle

    @ObservationIgnored private let player: NowPlayingService
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var currentKey = ""
    @ObservationIgnored private var cache: [String: [Line]] = [:]
    @ObservationIgnored private var fetchTask: Task<Void, Never>?

    init(player: NowPlayingService, settings: AppSettings) {
        self.player = player
        self.settings = settings
    }

    func start() {
        observeChanges({ [weak self] in
            _ = self?.player.title
            _ = self?.player.artist
            _ = self?.settings.lyricsEnabled
        }) { [weak self] in self?.trackChanged() }
        trackChanged()
    }

    /// The line being sung at `elapsed` seconds, if any.
    func line(at elapsed: Double) -> String? {
        guard state == .synced, !lines.isEmpty else { return nil }
        // Show lines a little early so they don't lag the vocals.
        let t = elapsed + 0.3
        var low = 0, high = lines.count - 1, found = -1
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= t { found = mid; low = mid + 1 } else { high = mid - 1 }
        }
        guard found >= 0 else { return nil }
        let text = lines[found].text
        return text.isEmpty ? "♪" : text
    }

    private func trackChanged() {
        let title = player.title, artist = player.artist
        let key = "\(artist)\u{1F}\(title)"
        guard settings.lyricsEnabled, !title.isEmpty else {
            fetchTask?.cancel()
            currentKey = ""
            lines = []
            state = .idle
            return
        }
        guard key != currentKey else { return }
        currentKey = key
        fetchTask?.cancel()
        if let cached = cache[key] {
            lines = cached
            state = cached.isEmpty ? .notFound : .synced
            return
        }
        lines = []
        state = .loading
        let album = player.album
        let duration = player.duration
        fetchTask = Task { [weak self] in
            // Wait for the duration/album to settle after a track change.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let result = await Self.fetch(title: title, artist: artist, album: album, duration: duration)
            guard !Task.isCancelled, let self, self.currentKey == key else { return }
            self.cache[key] = result.lines
            self.lines = result.lines
            self.state = !result.lines.isEmpty ? .synced : (result.hasPlain ? .plainOnly : .notFound)
        }
    }

    private nonisolated static func fetch(title: String, artist: String, album: String, duration: Double) async -> (lines: [Line], hasPlain: Bool) {
        var exact = URLComponents(string: "https://lrclib.net/api/get")!
        exact.queryItems = [
            .init(name: "track_name", value: title),
            .init(name: "artist_name", value: artist),
        ]
        if !album.isEmpty { exact.queryItems?.append(.init(name: "album_name", value: album)) }
        if duration > 0 { exact.queryItems?.append(.init(name: "duration", value: String(Int(duration.rounded())))) }

        if let record = await request(exact.url!) as? [String: Any] {
            let lines = parse(record["syncedLyrics"] as? String)
            if !lines.isEmpty { return (lines, true) }
        }

        // Fuzzy fallback: search and take the closest-duration match that has synced lyrics.
        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [.init(name: "track_name", value: title), .init(name: "artist_name", value: artist)]
        guard let results = await request(search.url!) as? [[String: Any]] else { return ([], false) }
        let synced = results.filter { ($0["syncedLyrics"] as? String)?.isEmpty == false }
        let best = synced.min { a, b in
            abs((a["duration"] as? Double ?? 0) - duration) < abs((b["duration"] as? Double ?? 0) - duration)
        }
        if let best, duration <= 0 || abs((best["duration"] as? Double ?? duration) - duration) < 8 {
            return (parse(best["syncedLyrics"] as? String), true)
        }
        return ([], results.contains { ($0["plainLyrics"] as? String)?.isEmpty == false })
    }

    private nonisolated static func request(_ url: URL) async -> Any? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("MyNotch/0.1 (macOS notch app)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// Parses LRC: lines like "[01:23.45] text" (a line may carry several time tags).
    private nonisolated static func parse(_ lrc: String?) -> [Line] {
        guard let lrc else { return [] }
        var lines: [Line] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                let parts = tag.split(separator: ":")
                if parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) {
                    times.append(minutes * 60 + seconds)
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { Line(time: $0, text: text) }
        }
        return lines.sorted { $0.time < $1.time }
    }
}

/// The current lyric line, updating with playback.
struct LyricLine: View {
    @Environment(LyricsService.self) private var lyrics
    @Environment(NowPlayingService.self) private var player
    var fallback: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let line = lyrics.line(at: player.elapsed(at: context.date))
            Text(line ?? fallback)
                .font(.system(size: 12, weight: line == nil ? .regular : .semibold))
                .foregroundStyle(line == nil ? .white.opacity(0.55) : player.accent.opacity(0.95))
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.25), value: line)
                .id(line ?? fallback)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }
}
