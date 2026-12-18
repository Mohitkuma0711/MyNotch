import AppKit

/// A snapshot of one display, with everything the island needs for layout.
struct DisplayInfo: Equatable, Identifiable {
    let id: String
    let frame: CGRect
    /// Size of the hardware camera housing, if this display has one.
    let notchSize: CGSize?
    let menuBarHeight: CGFloat
    let isBuiltin: Bool

    var hasNotch: Bool { notchSize != nil }

    /// Size of the closed island body: the real notch, or a fake pill on displays without one.
    var closedSize: CGSize {
        if let notchSize { return notchSize }
        return CGSize(width: 180, height: max(menuBarHeight, 24))
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    /// Stable across reconnects, unlike `NSScreen` instances or display IDs.
    var displayUUID: String? {
        guard let id = displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    var hardwareNotchSize: CGSize? {
        guard safeAreaInsets.top > 0,
              let left = auxiliaryTopLeftArea?.width,
              let right = auxiliaryTopRightArea?.width else { return nil }
        return CGSize(width: frame.width - left - right, height: safeAreaInsets.top)
    }

    var displayInfo: DisplayInfo? {
        guard let uuid = displayUUID else { return nil }
        return DisplayInfo(
            id: uuid,
            frame: frame,
            notchSize: hardwareNotchSize,
            menuBarHeight: frame.maxY - visibleFrame.maxY,
            isBuiltin: displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false
        )
    }
}

/// Publishes the current set of displays and notifies on real changes only.
@MainActor
final class ScreenManager {
    private(set) var displays: [DisplayInfo] = []
    var onChange: (([DisplayInfo]) -> Void)?
    private var observers: [NSObjectProtocol] = []

    init() {
        displays = Self.snapshot()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        // Frames can be stale right after wake; check again once things settle.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.refresh() }
            }
        })
    }

    func refresh() {
        let new = Self.snapshot()
        guard new != displays else { return }
        displays = new
        onChange?(new)
    }

    private static func snapshot() -> [DisplayInfo] {
        NSScreen.screens.compactMap(\.displayInfo)
    }
}
