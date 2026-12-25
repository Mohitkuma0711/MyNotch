import Foundation
import IOBluetooth

/// Announces Bluetooth audio devices (AirPods, headphones) connecting and disconnecting.
/// AirPods battery comes from `system_profiler SPBluetoothDataType` (read once, a few seconds after connecting).
/// Opt-in (Settings → Live Activities) because it triggers the Bluetooth permission prompt.
@MainActor
final class HeadphoneMonitor: NSObject {
    private let activities: ActivityCenter
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [IOBluetoothUserNotification] = []
    private var startedAt = Date()

    init(activities: ActivityCenter) {
        self.activities = activities
    }

    var isRunning: Bool { connectNotification != nil }

    func start() {
        guard connectNotification == nil else { return }
        startedAt = Date()
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
    }

    func stop() {
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
    }

    private static func isAudio(_ device: IOBluetoothDevice) -> Bool {
        // Major device class 0x04 = Audio/Video.
        device.deviceClassMajor == 0x04 || (device.name ?? "").localizedCaseInsensitiveContains("airpods")
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard Self.isAudio(device) else { return }
        if let token = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:))) {
            disconnectNotifications.append(token)
        }
        // Registration reports already-connected devices; don't announce those at launch.
        guard Date().timeIntervalSince(startedAt) > 2 else { return }
        let name = device.name ?? "Headphones"
        let address = device.addressString ?? ""
        Task { [activities] in
            // AirPods report battery a moment after connecting.
            try? await Task.sleep(for: .seconds(2.5))
            let battery = await Self.batteryLevel(name: name, address: address)
            activities.post(.headphones(name: name, connected: true, battery: battery), duration: 4)
        }
    }

    /// Lowest of the earbuds' (or the headset's) battery levels, if macOS reports one.
    private nonisolated static func batteryLevel(name: String, address: String) async -> Int? {
        await Task.detached(priority: .utility) { () -> Int? in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
            let normalizedAddress = address.replacingOccurrences(of: "-", with: ":").uppercased()
            for controller in controllers {
                guard let connected = controller["device_connected"] as? [[String: Any]] else { continue }
                for entry in connected {
                    guard let (deviceName, info) = entry.first, let info = info as? [String: Any] else { continue }
                    let entryAddress = (info["device_address"] as? String ?? "").uppercased()
                    guard deviceName == name || (!normalizedAddress.isEmpty && entryAddress == normalizedAddress) else { continue }
                    let keys = ["device_batteryLevelLeft", "device_batteryLevelRight", "device_batteryLevelMain", "device_batteryLevel"]
                    let levels = keys.compactMap { (info[$0] as? String).flatMap { Int($0.replacingOccurrences(of: "%", with: "")) } }
                    return levels.min()
                }
            }
            return nil
        }.value
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        disconnectNotifications.removeAll { $0 === notification }
        notification.unregister()
        activities.post(.headphones(name: device.name ?? "Headphones", connected: false, battery: nil))
    }
}
