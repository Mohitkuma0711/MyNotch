@preconcurrency import AVFoundation
import AppKit

/// Front-camera preview used as a mirror. The camera runs only while the Mirror tab is
/// visible *and* the user has tapped to start it; it stops when the tab disappears.
@MainActor
@Observable
final class MirrorService {
    enum State: Equatable {
        case idle, starting, running, denied, unavailable
    }

    private(set) var state: State = .idle

    @ObservationIgnored nonisolated(unsafe) let session = AVCaptureSession()
    @ObservationIgnored private let queue = DispatchQueue(label: "app.mynotch.mirror")
    @ObservationIgnored private var configured = false

    func start() {
        guard state == .idle || state == .denied else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            state = .starting
            NSApp.activate()
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted { self.run() } else { self.state = .denied }
            }
        default:
            state = .denied
        }
    }

    func stop() {
        guard state == .running || state == .starting else { return }
        state = .idle
        let session = self.session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    private func run() {
        guard configure() else {
            state = .unavailable
            return
        }
        state = .starting
        let session = self.session
        queue.async {
            session.startRunning()
            let running = session.isRunning
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard self.state == .starting else {
                        // Stopped while starting.
                        if running { self.queue.async { session.stopRunning() } }
                        return
                    }
                    self.state = running ? .running : .unavailable
                }
            }
        }
    }

    private func configure() -> Bool {
        if configured { return true }
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        guard let device = discovery.devices.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? discovery.devices.first,
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        session.sessionPreset = .high
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
        configured = !session.inputs.isEmpty
        return configured
    }
}
