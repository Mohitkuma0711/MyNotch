import Foundation
import IOBluetooth

/// Announces Bluetooth audio devices (AirPods, headphones) connecting and disconnecting.
/// Battery levels of AirPods aren't available through public APIs, so only connection state is shown.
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
        activities.post(.headphones(name: device.name ?? "Headphones", connected: true))
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        disconnectNotifications.removeAll { $0 === notification }
        notification.unregister()
        activities.post(.headphones(name: device.name ?? "Headphones", connected: false))
    }
}
