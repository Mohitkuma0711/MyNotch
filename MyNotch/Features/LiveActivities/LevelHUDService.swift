import AppKit
import CoreAudio
import SwiftUI

/// Shows volume and brightness changes in the closed island, as a level bar that updates in place.
/// Volume comes from CoreAudio property listeners (pushed, no polling). Brightness of the built-in
/// display comes from the private DisplayServices framework: polled quickly right after a brightness
/// key, and slowly otherwise (so the Control Center slider is caught too).
/// macOS still draws its own pop-up too; hiding that would need Accessibility access.
@MainActor
@Observable
final class LevelHUDService {
    enum Kind: Equatable {
        case volume, brightness
    }

    struct Level: Equatable {
        var kind: Kind
        var value: Float
        var muted: Bool

        var symbol: String {
            switch kind {
            case .brightness:
                return value < 0.5 ? "sun.min.fill" : "sun.max.fill"
            case .volume:
                if muted || value <= 0.001 { return "speaker.slash.fill" }
                if value < 0.34 { return "speaker.wave.1.fill" }
                if value < 0.67 { return "speaker.wave.2.fill" }
                return "speaker.wave.3.fill"
            }
        }
    }

    private(set) var current: Level?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var deviceListener: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var volumeListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var lastVolume: (Float, Bool)?
    @ObservationIgnored private var lastBrightness: Float?
    @ObservationIgnored private var slowPoll: Timer?
    @ObservationIgnored private var fastPollUntil = Date.distantPast
    @ObservationIgnored private var fastPoll: Timer?
    @ObservationIgnored private var keyMonitors: [Any] = []
    @ObservationIgnored private var running = false

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        guard !running else { return }
        running = true
        if settings.volumeHUD { startVolume() }
        if settings.brightnessHUD { startBrightness() }
    }

    func stop() {
        guard running else { return }
        running = false
        stopVolume()
        slowPoll?.invalidate()
        fastPoll?.invalidate()
        slowPoll = nil
        fastPoll = nil
        keyMonitors.forEach(NSEvent.removeMonitor)
        keyMonitors.removeAll()
        current = nil
    }

    private func show(_ level: Level) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { current = level }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { self?.current = nil }
        }
    }

    // MARK: Volume (CoreAudio)

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private func startVolume() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attachToDefaultDevice() }
        }
        AudioObjectAddPropertyListenerBlock(Self.system, &address, .main, listener)
        deviceListener = listener
        attachToDefaultDevice()
    }

    private func stopVolume() {
        detachDevice()
        if let deviceListener {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(Self.system, &address, .main, deviceListener)
        }
        deviceListener = nil
    }

    private func attachToDefaultDevice() {
        detachDevice()
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(Self.system, &address, 0, nil, &size, &id) == noErr, id != kAudioObjectUnknown else { return }
        device = id
        lastVolume = readVolume()

        // Some devices expose only per-channel volume, so listen on main and channels 1–2.
        for selector in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
            for element in [kAudioObjectPropertyElementMain, 1, 2] as [UInt32] {
                var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
                guard AudioObjectHasProperty(id, &a) else { continue }
                let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.volumeChanged() }
                }
                if AudioObjectAddPropertyListenerBlock(id, &a, .main, block) == noErr {
                    volumeListeners.append((a, block))
                }
            }
        }
    }

    private func detachDevice() {
        for (address, block) in volumeListeners {
            var a = address
            AudioObjectRemovePropertyListenerBlock(device, &a, .main, block)
        }
        volumeListeners.removeAll()
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func volumeChanged() {
        guard let reading = readVolume() else { return }
        defer { lastVolume = reading }
        guard settings.volumeHUD, let last = lastVolume,
              abs(last.0 - reading.0) > 0.001 || last.1 != reading.1 else { return }
        show(Level(kind: .volume, value: reading.0, muted: reading.1))
    }

    private func readVolume() -> (Float, Bool)? {
        func scalar(_ element: UInt32) -> Float? {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
            guard AudioObjectHasProperty(device, &a) else { return nil }
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr ? value : nil
        }
        let volume: Float
        if let main = scalar(kAudioObjectPropertyElementMain) {
            volume = main
        } else {
            let channels = [scalar(1), scalar(2)].compactMap { $0 }
            guard !channels.isEmpty else { return nil }
            volume = channels.reduce(0, +) / Float(channels.count)
        }
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(device, &a) {
            AudioObjectGetPropertyData(device, &a, 0, nil, &size, &muted)
        }
        return (volume, muted != 0)
    }

    // MARK: Brightness (DisplayServices, private)

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private static let getBrightness: GetBrightnessFn? = {
        guard let bundle = CFBundleCreate(kCFAllocatorDefault, URL(fileURLWithPath: "/System/Library/PrivateFrameworks/DisplayServices.framework") as CFURL),
              let pointer = CFBundleGetFunctionPointerForName(bundle, "DisplayServicesGetBrightness" as CFString) else { return nil }
        return unsafeBitCast(pointer, to: GetBrightnessFn.self)
    }()

    private static var builtInDisplay: CGDirectDisplayID? {
        NSScreen.screens.compactMap(\.displayID).first { CGDisplayIsBuiltin($0) != 0 }
    }

    private func readBrightness() -> Float? {
        guard let fn = Self.getBrightness, let display = Self.builtInDisplay else { return nil }
        var value: Float = 0
        return fn(display, &value) == 0 ? value : nil
    }

    private func startBrightness() {
        guard Self.getBrightness != nil else { return }
        lastBrightness = readBrightness()
        slowPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.brightnessTick() }
        }
        // Brightness keys arrive as system-defined media-key events (subtype 8); key codes 2 and 3.
        let handler: (NSEvent) -> Void = { [weak self] event in
            guard event.subtype.rawValue == 8 else { return }
            let key = (event.data1 & 0xFFFF0000) >> 16
            guard key == 2 || key == 3 else { return }
            MainActor.assumeIsolated { self?.beginFastPolling() }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined, handler: handler) {
            keyMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .systemDefined, handler: { handler($0); return $0 }) {
            keyMonitors.append(local)
        }
    }

    private func beginFastPolling() {
        fastPollUntil = Date().addingTimeInterval(2)
        guard fastPoll == nil else { return }
        fastPoll = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.brightnessTick()
                if Date() > self.fastPollUntil {
                    timer.invalidate()
                    self.fastPoll = nil
                }
            }
        }
    }

    private func brightnessTick() {
        guard let value = readBrightness() else { return }
        defer { lastBrightness = value }
        guard settings.brightnessHUD, let last = lastBrightness, abs(last - value) > 0.004 else { return }
        show(Level(kind: .brightness, value: value, muted: false))
    }
}

/// Closed-state wings for a volume or brightness change.
struct LevelWings {
    struct Leading: View {
        let level: LevelHUDService.Level
        var body: some View {
            Image(systemName: level.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22)
                .padding(.leading, 8)
        }
    }

    struct Trailing: View {
        let level: LevelHUDService.Level
        var body: some View {
            let fraction = level.kind == .volume && level.muted ? 0 : CGFloat(min(max(level.value, 0), 1))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(.white)
                    .frame(width: 44 * fraction)
                    .animation(.spring(response: 0.25, dampingFraction: 0.9), value: fraction)
            }
            .frame(width: 44, height: 5)
            .padding(.trailing, 10)
        }
    }
}
