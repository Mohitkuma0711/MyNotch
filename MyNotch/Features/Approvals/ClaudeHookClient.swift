import Foundation

/// Runs when Claude Code invokes `MyNotch --claude-hook` as a `PermissionRequest` (or `PreToolUse`) hook.
/// Forwards the hook JSON to the running app and prints Claude Code's decision JSON.
/// If the app isn't running, or the user picks "Ask in Terminal", it prints nothing and exits 0,
/// so Claude Code falls back to its normal permission prompt.
enum ClaudeHookClient {
    static let flag = "--claude-hook"

    static func run() -> Int32 {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let hook = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else { return 0 }
        let event = hook["hook_event_name"] as? String ?? "PermissionRequest"
        guard event == "PermissionRequest" || event == "PreToolUse" else { return 0 }

        guard let fd = UnixSocket.connect(to: UnixSocket.approvalPath) else { return 0 }
        defer { close(fd) }
        UnixSocket.setNoSigPipe(fd)
        // Stay under Claude Code's default 600 s hook timeout.
        UnixSocket.setReceiveTimeout(fd, seconds: 590)

        let request: [String: Any] = ["id": UUID().uuidString, "hook": hook]
        guard var payload = try? JSONSerialization.data(withJSONObject: request) else { return 0 }
        payload.append(0x0A)
        guard UnixSocket.writeAll(fd, payload),
              let line = UnixSocket.readLine(fd),
              let reply = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let decision = reply["decision"] as? String,
              decision == "allow" || decision == "deny" else { return 0 }

        let message = reply["message"] as? String ?? "Denied from MyNotch"
        let output: [String: Any]
        if event == "PermissionRequest" {
            var body: [String: Any] = ["behavior": decision]
            if decision == "deny" { body["message"] = message }
            output = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": body]]
        } else {
            output = ["hookSpecificOutput": [
                "hookEventName": "PreToolUse",
                "permissionDecision": decision,
                "permissionDecisionReason": decision == "allow" ? "Approved in MyNotch" : message,
            ]]
        }
        if let data = try? JSONSerialization.data(withJSONObject: output) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data([0x0A]))
        }
        return 0
    }
}
