import Foundation

/// Streams system-wide Now Playing info on macOS 15.4+ through the bundled, BSD-3 licensed
/// MediaRemoteAdapter (github.com/ungive/mediaremote-adapter). The adapter runs inside
/// `/usr/bin/perl` and prints one JSON object per line: `{"payload": {...}, "diff": Bool}`.
final class MediaRemoteAdapterSource: @unchecked Sendable {
    typealias UpdateHandler = @MainActor (_ payload: [String: Any], _ isDiff: Bool) -> Void

    private let onUpdate: UpdateHandler
    private let lock = NSLock()
    private var process: Process?
    private var buffer = Data()
    private var stopped = false
    private var restarts = 0

    init(onUpdate: @escaping UpdateHandler) {
        self.onUpdate = onUpdate
    }

    private static var resources: (script: URL, framework: URL, testClient: URL)? {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("MediaRemoteAdapter") else { return nil }
        let script = dir.appendingPathComponent("mediaremote-adapter.pl")
        let framework = dir.appendingPathComponent("MediaRemoteAdapter.framework")
        let testClient = dir.appendingPathComponent("MediaRemoteAdapterTestClient")
        guard FileManager.default.fileExists(atPath: script.path),
              FileManager.default.fileExists(atPath: framework.path) else { return nil }
        return (script, framework, testClient)
    }

    /// Runs the adapter's self-test (exit code 0 = usable on this OS). Times out after 8 s.
    static func checkSupported() async -> Bool {
        guard let res = resources else { return false }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
                process.arguments = [res.script.path, res.framework.path, res.testClient.path, "test"]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(returning: false)
                    return
                }
                let deadline = Date().addingTimeInterval(8)
                while process.isRunning, Date() < deadline { usleep(50_000) }
                if process.isRunning {
                    process.terminate()
                    continuation.resume(returning: false)
                } else {
                    continuation.resume(returning: process.terminationStatus == 0)
                }
            }
        }
    }

    func start() {
        lock.lock(); stopped = false; lock.unlock()
        launch()
    }

    func stop() {
        lock.lock()
        stopped = true
        let process = self.process
        self.process = nil
        lock.unlock()
        (process?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        if process?.isRunning == true { process?.terminate() }
    }

    private func launch() {
        guard let res = Self.resources else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [res.script.path, res.framework.path, "stream", "--debounce=40"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            self?.consume(data)
        }
        process.terminationHandler = { [weak self] _ in
            self?.handleTermination()
        }

        do {
            try process.run()
            lock.lock(); self.process = process; lock.unlock()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
        }
    }

    private func handleTermination() {
        lock.lock()
        let shouldRestart = !stopped && restarts < 5
        restarts += 1
        buffer.removeAll()
        lock.unlock()
        guard shouldRestart else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in self?.launch() }
    }

    /// Called on the pipe's background queue; splits the byte stream into JSON lines.
    private func consume(_ data: Data) {
        lock.lock()
        buffer.append(data)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            lines.append(buffer.subdata(in: buffer.startIndex..<newline))
            buffer.removeSubrange(buffer.startIndex...newline)
        }
        lock.unlock()

        for line in lines where !line.isEmpty {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            let payload = object["payload"] as? [String: Any] ?? [:]
            let isDiff = object["diff"] as? Bool ?? false
            let handler = onUpdate
            DispatchQueue.main.async {
                MainActor.assumeIsolated { handler(payload, isDiff) }
            }
        }
    }
}
