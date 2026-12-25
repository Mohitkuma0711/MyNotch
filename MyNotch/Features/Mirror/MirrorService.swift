@preconcurrency import AVFoundation
import AppKit

/// Front-camera preview used as a mirror. The camera runs only while the Mirror tab is
/// visible *and* the user has tapped to start it; it stops when the tab disappears.
///
/// Every start builds a brand-new `AVCaptureSession` and every stop tears it down
/// completely. Reusing one session across stop/start (with preview layers attached and
/// detached in between) leaves it black or unable to restart after the first use.
@MainActor
@Observable
final class MirrorService {
    enum State: Equatable {
        case idle, starting, running, denied, unavailable
    }

    private(set) var state: State = .idle
    /// The live session while the mirror is on; `nil` when it is off.
    private(set) var session: AVCaptureSession?

    /// All capture-session work happens here, never on the main thread.
    @ObservationIgnored private let queue = DispatchQueue(label: "app.mynotch.mirror")
    /// The view that started the camera. Only that view may stop it, so a late
    /// `onDisappear` from an old island (closing animation, another display) can't
    /// kill the camera a newer view just started.
    @ObservationIgnored private var owner: UUID?
    /// Bumped on every start/stop so a slow start from an earlier attempt can't
    /// overwrite the state of a newer one.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func start(owner: UUID? = nil) {
        if let owner { self.owner = owner }
        guard state == .idle || state == .denied || state == .unavailable else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            state = .starting
            generation += 1
            let gen = generation
            NSApp.activate()
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard gen == self.generation else { return }
                if granted {
                    self.run()
                } else {
                    self.state = .denied
                }
            }
        default:
            state = .denied
        }
    }

    /// Stops the camera. Pass the caller's `owner` id to stop only if that caller started it.
    func stop(owner: UUID? = nil) {
        if let owner, let current = self.owner, owner != current { return }
        self.owner = nil
        guard state == .running || state == .starting else { return }
        tearDown()
        state = .idle
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Session lifecycle

    private func run() {
        tearDown() // drop anything left from a previous use
        generation += 1
        let gen = generation
        state = .starting

        queue.async {
            let session = Self.makeSession()
            session?.startRunning()
            let running = session?.isRunning ?? false
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard gen == self.generation else {
                        // Stopped (or restarted) while this one was starting: discard it.
                        if let session { self.queue.async { Self.dispose(session) } }
                        return
                    }
                    guard let session, running else {
                        if let session { self.queue.async { Self.dispose(session) } }
                        self.state = .unavailable
                        return
                    }
                    self.session = session
                    self.observe(session)
                    self.state = .running
                }
            }
        }
    }

    /// Stops and releases the current session (if any) and invalidates pending starts.
    private func tearDown() {
        generation += 1
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        guard let old = session else { return }
        session = nil
        queue.async { Self.dispose(old) }
    }

    private func observe(_ session: AVCaptureSession) {
        let center = NotificationCenter.default
        // If the camera is taken away or errors out, go back to idle so the user can tap again
        // instead of being stuck on a frozen preview.
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observers.append(center.addObserver(forName: name, object: session, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.handleUnexpectedStop() }
            })
        }
    }

    private func handleUnexpectedStop() {
        guard state == .running || state == .starting else { return }
        tearDown()
        state = .idle
    }

    // MARK: - Capture queue helpers

    nonisolated private static func makeSession() -> AVCaptureSession? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        guard let device = discovery.devices.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? discovery.devices.first,
              let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        let session = AVCaptureSession()
        session.beginConfiguration()
        if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            return nil
        }
        session.addInput(input)
        session.commitConfiguration()
        return session
    }

    nonisolated private static func dispose(_ session: AVCaptureSession) {
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        for input in session.inputs { session.removeInput(input) }
        session.commitConfiguration()
    }
}
