import AppKit

/// One app-wide set of mouse monitors, fanned out to every island.
/// Global monitors see events destined for other apps; local monitors see our own.
/// Mouse (not keyboard) monitoring needs no Accessibility permission.
@MainActor
final class PointerMonitor {
    enum Event {
        case moved(NSPoint)
        case down(NSPoint)
        case dragged(NSPoint)
        case up(NSPoint)
    }

    static let shared = PointerMonitor()

    private var handlers: [UUID: (Event) -> Void] = [:]
    private var monitors: [Any] = []

    func add(_ handler: @escaping (Event) -> Void) -> UUID {
        let id = UUID()
        handlers[id] = handler
        startIfNeeded()
        return id
    }

    func remove(_ id: UUID) {
        handlers[id] = nil
    }

    private func startIfNeeded() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.dispatch(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.dispatch(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func dispatch(_ event: NSEvent) {
        let point = NSEvent.mouseLocation
        let mapped: Event
        switch event.type {
        case .mouseMoved: mapped = .moved(point)
        case .leftMouseDown, .rightMouseDown: mapped = .down(point)
        case .leftMouseDragged: mapped = .dragged(point)
        case .leftMouseUp: mapped = .up(point)
        default: return
        }
        for handler in handlers.values { handler(mapped) }
    }
}
