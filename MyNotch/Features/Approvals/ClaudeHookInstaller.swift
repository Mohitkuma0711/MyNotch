import Foundation

/// Adds/removes MyNotch's `PermissionRequest` hook in ~/.claude/settings.json (user-initiated only).
/// A backup of the previous file is written next to it first.
enum ClaudeHookInstaller {
    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    static var command: String {
        "\"\(Bundle.main.executablePath ?? "/Applications/MyNotch.app/Contents/MacOS/MyNotch")\" \(ClaudeHookClient.flag)"
    }

    static var hookEntry: [String: Any] {
        ["matcher": "*", "hooks": [["type": "command", "command": command, "timeout": 600]]]
    }

    /// JSON snippet for manual installation.
    static var snippet: String {
        let object: [String: Any] = ["hooks": ["PermissionRequest": [hookEntry]]]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func load() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        let data = try Data(contentsOf: settingsURL)
        if data.isEmpty { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return object
    }

    private static func isOurs(_ entry: Any) -> Bool {
        guard let group = entry as? [String: Any], let hooks = group["hooks"] as? [[String: Any]] else { return false }
        return hooks.contains { ($0["command"] as? String)?.contains(ClaudeHookClient.flag) == true }
    }

    static var isInstalled: Bool {
        guard let settings = try? load(),
              let hooks = settings["hooks"] as? [String: Any],
              let entries = hooks["PermissionRequest"] as? [Any] else { return false }
        return entries.contains(where: isOurs)
    }

    static func install() throws {
        var settings = try load()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        var entries = (hooks["PermissionRequest"] as? [Any] ?? []).filter { !isOurs($0) }
        entries.append(hookEntry)
        hooks["PermissionRequest"] = entries
        settings["hooks"] = hooks
        try save(settings)
    }

    static func uninstall() throws {
        var settings = try load()
        guard var hooks = settings["hooks"] as? [String: Any] else { return }
        let entries = (hooks["PermissionRequest"] as? [Any] ?? []).filter { !isOurs($0) }
        if entries.isEmpty { hooks["PermissionRequest"] = nil } else { hooks["PermissionRequest"] = entries }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try save(settings)
    }

    private static func save(_ settings: [String: Any]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: settingsURL.path) {
            let backup = settingsURL.appendingPathExtension("mynotch-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: settingsURL, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }
}
