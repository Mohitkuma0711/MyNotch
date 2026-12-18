import Foundation

struct ApprovalRequest: Identifiable, Equatable, Sendable {
    let id: String
    let event: String
    let toolName: String
    let summary: String
    let detail: String?
    let cwd: String?
    let receivedAt: Date

    var projectName: String {
        guard let cwd, !cwd.isEmpty else { return "Claude Code" }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }

    var symbol: String {
        switch toolName {
        case "Bash": "terminal.fill"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": "pencil.line"
        case "Read": "doc.text"
        case "WebFetch", "WebSearch": "globe"
        default: toolName.hasPrefix("mcp__") ? "puzzlepiece.extension.fill" : "wrench.and.screwdriver.fill"
        }
    }

    var displayToolName: String {
        guard toolName.hasPrefix("mcp__") else { return toolName }
        let parts = toolName.split(separator: "_", omittingEmptySubsequences: true)
        return parts.dropFirst().joined(separator: " · ")
    }

    static func parse(id: String, hook: [String: Any]) -> ApprovalRequest {
        let tool = hook["tool_name"] as? String ?? "Tool"
        let input = hook["tool_input"] as? [String: Any] ?? [:]
        let cwd = hook["cwd"] as? String

        func relative(_ path: String) -> String {
            guard let cwd, path.hasPrefix(cwd + "/") else { return path }
            return String(path.dropFirst(cwd.count + 1))
        }
        func clip(_ text: String?, _ limit: Int = 600) -> String? {
            guard let text, !text.isEmpty else { return nil }
            return text.count > limit ? String(text.prefix(limit)) + "…" : text
        }

        let summary: String
        var detail: String?
        if let command = input["command"] as? String {
            summary = command
            detail = input["description"] as? String
        } else if let path = input["file_path"] as? String ?? input["notebook_path"] as? String {
            summary = relative(path)
            detail = clip(input["new_string"] as? String ?? input["content"] as? String ?? input["new_source"] as? String, 400)
        } else if let url = input["url"] as? String {
            summary = url
            detail = clip(input["prompt"] as? String)
        } else if let query = input["query"] as? String ?? input["pattern"] as? String {
            summary = query
        } else if let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]),
                  let json = String(data: data, encoding: .utf8) {
            summary = clip(json, 400) ?? tool
        } else {
            summary = tool
        }
        return ApprovalRequest(
            id: id,
            event: hook["hook_event_name"] as? String ?? "PermissionRequest",
            toolName: tool,
            summary: clip(summary, 1200) ?? tool,
            detail: detail,
            cwd: cwd,
            receivedAt: Date()
        )
    }
}

/// Accepts hook connections on a Unix socket. Each connection carries one request line and
/// waits for one reply line. If the hook process goes away first (Claude Code timed out or was
/// interrupted), the request is withdrawn.
final class ApprovalServer: @unchecked Sendable {
    private final class Connection: @unchecked Sendable {
        let fd: Int32
        private let lock = NSLock()
        private var replied = false

        init(fd: Int32) { self.fd = fd }

        var hasReplied: Bool {
            lock.lock(); defer { lock.unlock() }
            return replied
        }

        func reply(_ object: [String: Any]) {
            lock.lock()
            guard !replied else { lock.unlock(); return }
            replied = true
            lock.unlock()
            if var data = try? JSONSerialization.data(withJSONObject: object) {
                data.append(0x0A)
                UnixSocket.writeAll(fd, data)
            }
            // Wakes the reader thread, which closes the descriptor.
            shutdown(fd, SHUT_RDWR)
        }
    }

    private let path = UnixSocket.approvalPath
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var connections: [String: Connection] = [:]
    private let onRequest: @MainActor (ApprovalRequest) -> Void
    private let onWithdraw: @MainActor (String) -> Void

    init(onRequest: @escaping @MainActor (ApprovalRequest) -> Void, onWithdraw: @escaping @MainActor (String) -> Void) {
        self.onRequest = onRequest
        self.onWithdraw = onWithdraw
    }

    var isListening: Bool {
        lock.lock(); defer { lock.unlock() }
        return listenFD >= 0
    }

    func start() {
        guard !isListening, let fd = UnixSocket.listen(at: path) else { return }
        lock.lock(); listenFD = fd; lock.unlock()
        Thread.detachNewThread { [weak self] in self?.acceptLoop(fd) }
    }

    func stop() {
        lock.lock()
        let fd = listenFD
        listenFD = -1
        let open = Array(connections.values)
        lock.unlock()
        if fd >= 0 {
            shutdown(fd, SHUT_RDWR)
            close(fd)
            unlink(path)
        }
        open.forEach { $0.reply(["decision": "ask"]) }
    }

    func reply(to id: String, decision: String, message: String? = nil) {
        lock.lock()
        let connection = connections[id]
        lock.unlock()
        var object: [String: Any] = ["decision": decision]
        if let message { object["message"] = message }
        connection?.reply(object)
    }

    private func acceptLoop(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            UnixSocket.setNoSigPipe(client)
            Thread.detachNewThread { [weak self] in self?.serve(client) }
        }
    }

    private func serve(_ fd: Int32) {
        UnixSocket.setReceiveTimeout(fd, seconds: 10)
        guard let line = UnixSocket.readLine(fd),
              let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let id = object["id"] as? String,
              let hook = object["hook"] as? [String: Any] else {
            close(fd)
            return
        }
        let request = ApprovalRequest.parse(id: id, hook: hook)
        let connection = Connection(fd: fd)
        lock.lock(); connections[id] = connection; lock.unlock()

        let onRequest = self.onRequest
        DispatchQueue.main.async { MainActor.assumeIsolated { onRequest(request) } }

        // Block until the hook disconnects or we reply (reply() shuts the socket down).
        UnixSocket.setReceiveTimeout(fd, seconds: 0)
        var byte: UInt8 = 0
        while read(fd, &byte, 1) > 0 {}

        lock.lock(); connections[id] = nil; lock.unlock()
        let replied = connection.hasReplied
        close(fd)
        if !replied {
            let onWithdraw = self.onWithdraw
            DispatchQueue.main.async { MainActor.assumeIsolated { onWithdraw(id) } }
        }
    }
}
