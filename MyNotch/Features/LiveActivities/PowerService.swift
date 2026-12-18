import Foundation
import IOKit.ps

/// Battery state from IOKit power sources, pushed (not polled) via a run-loop source.
@MainActor
@Observable
final class PowerService {
    private(set) var hasBattery = false
    private(set) var percent = 100
    private(set) var isCharging = false
    private(set) var isPluggedIn = false
    /// Minutes until full, when charging and known.
    private(set) var minutesToFull: Int?

    @ObservationIgnored private var runLoopSource: CFRunLoopSource?
    @ObservationIgnored private let activities: ActivityCenter
    @ObservationIgnored private let settings: AppSettings

    init(activities: ActivityCenter, settings: AppSettings) {
        self.activities = activities
        self.settings = settings
    }

    func start() {
        read(announce: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let service = Unmanaged<PowerService>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { service.read(announce: true) }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        runLoopSource = source
    }

    func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode) }
        runLoopSource = nil
    }

    private func read(announce: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let newPercent = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
            let newPlugged = (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let newCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            let toFull = description[kIOPSTimeToFullChargeKey] as? Int

            if announce, settings.batteryActivities {
                if newPlugged, !isPluggedIn {
                    activities.post(.charging(percent: newPercent))
                } else if !newPlugged, isPluggedIn {
                    activities.post(.unplugged(percent: newPercent))
                } else if !newPlugged, [20, 10, 5].contains(where: { newPercent <= $0 && percent > $0 }) {
                    activities.post(.lowBattery(percent: newPercent), duration: 4)
                }
            }

            hasBattery = true
            percent = newPercent
            isPluggedIn = newPlugged
            isCharging = newCharging
            minutesToFull = (toFull ?? -1) > 0 ? toFull : nil
            return
        }
        hasBattery = false
    }
}
