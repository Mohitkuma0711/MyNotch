import Foundation
import SwiftUI

/// Token usage of Claude Code on this Mac, read from its local session logs
/// (~/.claude/projects/<project>/<session>.jsonl). Nothing is sent anywhere.
@MainActor
@Observable
final class ClaudeUsageService {
    struct Record: Sendable {
        let date: Date
        let model: String
        let input: Int
        let output: Int
        let cacheWrite: Int
        let cacheRead: Int
        let session: String
        let project: String
        /// API message + request id; resumed sessions can repeat a response in another file.
        let key: String

        var total: Int { input + output + cacheWrite + cacheRead }
    }

    struct Block {
        let start: Date
        let end: Date
        let tokens: Int
        let messages: Int
        var isActive: Bool { end > Date() }
    }

    struct ModelShare: Identifiable {
        let model: String
        let tokens: Int
        var id: String { model }
    }

    struct DayTotal: Identifiable {
        let day: Date
        let tokens: Int
        var id: Date { day }
    }

    struct SessionSummary: Identifiable {
        let id: String
        let project: String
        let lastActive: Date
        let tokens: Int
    }

    private(set) var block: Block?
    private(set) var todayTokens = 0
    private(set) var todayOutput = 0
    private(set) var todayMessages = 0
    private(set) var todayModels: [ModelShare] = []
    private(set) var week: [DayTotal] = []
    private(set) var sessions: [SessionSummary] = []
    private(set) var lastUpdated: Date?
    private(set) var isLoading = false
    private(set) var hasLogs = true

    @ObservationIgnored private let reader = LogReader()
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var viewers = 0

    /// Refreshes now and every 30 s while at least one view is showing.
    func beginViewing() {
        viewers += 1
        refresh()
        guard refreshTimer == nil else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func endViewing() {
        viewers = max(0, viewers - 1)
        guard viewers == 0 else { return }
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        let reader = reader
        Task.detached(priority: .utility) {
            let (records, found) = await reader.load(since: Date().addingTimeInterval(-7 * 86400))
            await MainActor.run {
                self.apply(records)
                self.hasLogs = found
                self.isLoading = false
                self.lastUpdated = Date()
            }
        }
    }

    private func apply(_ records: [Record]) {
        let calendar = Calendar.current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)

        // 5-hour blocks, as Claude Code counts them: a block starts at the hour of the first
        // message after the previous block ended, and lasts five hours.
        var current: (start: Date, end: Date, tokens: Int, messages: Int)?
        for record in records {
            if let c = current, record.date < c.end {
                current = (c.start, c.end, c.tokens + record.total, c.messages + 1)
            } else {
                let start = calendar.dateInterval(of: .hour, for: record.date)?.start ?? record.date
                current = (start, start.addingTimeInterval(5 * 3600), record.total, 1)
            }
        }
        block = current.map { Block(start: $0.start, end: $0.end, tokens: $0.tokens, messages: $0.messages) }

        let today = records.filter { $0.date >= startOfToday }
        todayTokens = today.reduce(0) { $0 + $1.total }
        todayOutput = today.reduce(0) { $0 + $1.output }
        todayMessages = today.count
        todayModels = Dictionary(grouping: today, by: { Self.shortModel($0.model) })
            .map { ModelShare(model: $0.key, tokens: $0.value.reduce(0) { $0 + $1.total }) }
            .sorted { $0.tokens > $1.tokens }

        week = (0..<7).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: startOfToday),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let tokens = records.lazy.filter { $0.date >= day && $0.date < next }.reduce(0) { $0 + $1.total }
            return DayTotal(day: day, tokens: tokens)
        }

        sessions = Dictionary(grouping: records, by: \.session)
            .compactMap { id, items -> SessionSummary? in
                guard let last = items.max(by: { $0.date < $1.date }) else { return nil }
                return SessionSummary(id: id, project: last.project, lastActive: last.date, tokens: items.reduce(0) { $0 + $1.total })
            }
            .sorted { $0.lastActive > $1.lastActive }
            .prefix(4)
            .map { $0 }
    }

    static func shortModel(_ id: String) -> String {
        let lower = id.lowercased()
        for family in ["fable", "mythos", "opus", "sonnet", "haiku"] where lower.contains(family) {
            return family.capitalized
        }
        return id.isEmpty ? "Other" : id
    }

    static func format(_ tokens: Int) -> String {
        switch tokens {
        case 1_000_000_000...: String(format: "%.1fB", Double(tokens) / 1e9)
        case 1_000_000...: String(format: "%.1fM", Double(tokens) / 1e6)
        case 1_000...: String(format: "%.1fK", Double(tokens) / 1e3)
        default: "\(tokens)"
        }
    }
}

/// Parses session logs off the main thread, re-reading only files that changed.
private actor LogReader {
    private struct Cached {
        let modified: Date
        let size: Int
        let records: [ClaudeUsageService.Record]
    }

    private var cache: [String: Cached] = [:]
    private let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects", isDirectory: true)

    func load(since cutoff: Date) -> ([ClaudeUsageService.Record], Bool) {
        let fm = FileManager.default
        guard let projects = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return ([], false) }
        var all: [ClaudeUsageService.Record] = []
        var live: Set<String> = []
        for project in projects {
            guard let files = try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
            for file in files where file.pathExtension == "jsonl" {
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                guard let modified = values?.contentModificationDate, modified >= cutoff else { continue }
                let size = values?.fileSize ?? 0
                live.insert(file.path)
                let records: [ClaudeUsageService.Record]
                if let cached = cache[file.path], cached.modified == modified, cached.size == size {
                    records = cached.records
                } else {
                    records = parse(file)
                    cache[file.path] = Cached(modified: modified, size: size, records: records)
                }
                all.append(contentsOf: records)
            }
        }
        cache = cache.filter { live.contains($0.key) }
        var seen: Set<String> = []
        all = all.filter { $0.date >= cutoff && ($0.key.isEmpty || seen.insert($0.key).inserted) }
        all.sort { $0.date < $1.date }
        return (all, true)
    }

    private func parse(_ url: URL) -> [ClaudeUsageService.Record] {
        var seen: Set<String> = []
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var result: [ClaudeUsageService.Record] = []
        let usageMarker = Data("\"usage\"".utf8)
        for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: usageMarker) != nil {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  object["type"] as? String == "assistant",
                  let message = object["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any],
                  let stamp = object["timestamp"] as? String,
                  let date = iso.date(from: stamp) else { continue }
            // Streaming writes several lines for one API response; count each response once.
            let key = "\(message["id"] as? String ?? "")|\(object["requestId"] as? String ?? "")"
            let dedupeKey = key == "|" ? "" : key
            if !dedupeKey.isEmpty {
                guard seen.insert(dedupeKey).inserted else { continue }
            }
            let cwd = object["cwd"] as? String ?? ""
            result.append(ClaudeUsageService.Record(
                date: date,
                model: message["model"] as? String ?? "",
                input: usage["input_tokens"] as? Int ?? 0,
                output: usage["output_tokens"] as? Int ?? 0,
                cacheWrite: usage["cache_creation_input_tokens"] as? Int ?? 0,
                cacheRead: usage["cache_read_input_tokens"] as? Int ?? 0,
                session: object["sessionId"] as? String ?? url.deletingPathExtension().lastPathComponent,
                project: cwd.isEmpty ? url.deletingLastPathComponent().lastPathComponent : (cwd as NSString).lastPathComponent,
                key: dedupeKey
            ))
        }
        return result
    }
}
