import AppKit
import Observation

struct LauncherItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case app, file, shortcut, website
    }

    let id: UUID
    var kind: Kind
    var name: String
    /// File path for apps and files, shortcut name for shortcuts, URL string for websites.
    var target: String
}

/// Pinned apps, files/folders, Apple Shortcuts and websites, launched from the notch.
/// Persists as JSON in Application Support.
@MainActor
@Observable
final class LauncherStore {
    private(set) var items: [LauncherItem] = []
    /// Names of the user's Apple Shortcuts (from `shortcuts list`).
    private(set) var availableShortcuts: [String] = []
    /// Shortcuts currently running, so the tile can show progress.
    private(set) var running: Set<UUID> = []
    private(set) var lastError: String?

    @ObservationIgnored private static let fileURL = AppPaths.file("launcher.json")
    @ObservationIgnored private static let shortcutsTool = URL(fileURLWithPath: "/usr/bin/shortcuts")

    init() {
        if let saved = JSONStore.load([LauncherItem].self, from: Self.fileURL) {
            items = saved
        } else {
            items = Self.defaultItems()
        }
    }

    var shortcutsAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: Self.shortcutsTool.path)
    }

    // MARK: Editing

    func add(urls: [URL]) {
        for url in urls where url.isFileURL {
            let path = url.standardizedFileURL.path
            guard !items.contains(where: { $0.target == path }) else { continue }
            let isApp = url.pathExtension.lowercased() == "app"
            let name = isApp
                ? FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                : FileManager.default.displayName(atPath: path)
            items.append(LauncherItem(id: UUID(), kind: isApp ? .app : .file, name: name, target: path))
        }
        save()
    }

    func addShortcut(named name: String) {
        guard !items.contains(where: { $0.kind == .shortcut && $0.target == name }) else { return }
        items.append(LauncherItem(id: UUID(), kind: .shortcut, name: name, target: name))
        save()
    }

    /// Accepts "example.com" or a full URL. Returns false if it doesn't look like a web address.
    @discardableResult
    func addWebsite(_ raw: String, name: String? = nil) -> Bool {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return false }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host(), host.contains(".") || host == "localhost" else { return false }
        let title = name?.trimmingCharacters(in: .whitespaces).nilIfEmpty
            ?? host.replacingOccurrences(of: "www.", with: "")
        items.append(LauncherItem(id: UUID(), kind: .website, name: title, target: url.absoluteString))
        save()
        return true
    }

    func remove(_ item: LauncherItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func move(_ item: LauncherItem, by offset: Int) {
        guard let index = items.firstIndex(of: item) else { return }
        let target = min(max(index + offset, 0), items.count - 1)
        guard target != index else { return }
        items.move(fromOffsets: IndexSet(integer: index), toOffset: target > index ? target + 1 : target)
        save()
    }

    func rename(_ item: LauncherItem, to name: String) {
        guard let index = items.firstIndex(of: item), let name = name.trimmingCharacters(in: .whitespaces).nilIfEmpty else { return }
        items[index].name = name
        save()
    }

    // MARK: Launching

    func exists(_ item: LauncherItem) -> Bool {
        switch item.kind {
        case .app, .file: FileManager.default.fileExists(atPath: item.target)
        case .shortcut, .website: true
        }
    }

    func launch(_ item: LauncherItem) {
        lastError = nil
        switch item.kind {
        case .app:
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: item.target), configuration: config) { _, error in
                if let error { Task { @MainActor in self.lastError = error.localizedDescription } }
            }
        case .file:
            if !NSWorkspace.shared.open(URL(fileURLWithPath: item.target)) {
                lastError = "Couldn't open \(item.name)"
            }
        case .website:
            if let url = URL(string: item.target) { NSWorkspace.shared.open(url) }
        case .shortcut:
            runShortcut(item)
        }
    }

    func reveal(_ item: LauncherItem) {
        switch item.kind {
        case .app, .file:
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.target)])
        case .shortcut:
            let encoded = item.target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? item.target
            if let url = URL(string: "shortcuts://open-shortcut?name=\(encoded)") { NSWorkspace.shared.open(url) }
        case .website:
            if let url = URL(string: item.target) { NSWorkspace.shared.open(url) }
        }
    }

    private func runShortcut(_ item: LauncherItem) {
        guard !running.contains(item.id) else { return }
        running.insert(item.id)
        let name = item.target
        let tool = Self.shortcutsTool
        Task.detached {
            let result = Self.run(tool, ["run", name])
            await MainActor.run {
                self.running.remove(item.id)
                if result.status != 0 {
                    let message = result.error.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.lastError = message.isEmpty ? "“\(name)” failed" : message
                }
            }
        }
    }

    /// Reloads the list of the user's Apple Shortcuts in the background.
    func refreshShortcuts() {
        guard shortcutsAvailable else { return }
        let tool = Self.shortcutsTool
        Task.detached {
            let result = Self.run(tool, ["list"])
            let names = result.output
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            await MainActor.run { self.availableShortcuts = names }
        }
    }

    private nonisolated static func run(_ tool: URL, _ arguments: [String]) -> (status: Int32, output: String, error: String) {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }
        // Read before waiting so a large output can't fill the pipe and block the child.
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }

    // MARK: Persistence

    private func save() {
        JSONStore.save(items, to: Self.fileURL)
    }

    /// A few useful system apps so the tab isn't empty on first launch.
    private static func defaultItems() -> [LauncherItem] {
        let ids = ["com.apple.finder", "com.apple.Safari", "com.apple.Notes", "com.apple.systempreferences"]
        return ids.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return LauncherItem(id: UUID(), kind: .app, name: name, target: url.path)
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
