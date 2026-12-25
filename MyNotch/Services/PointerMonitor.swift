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
        case scroll(NSPoint, Scroll)
    }

    /// A trackpad / Magic Mouse scroll step, expressed in *finger* direction:
    /// positive `dx` = fingers moving right, positive `dy` = fingers moving down,
    /// whatever the "natural scrolling" setting is.
    struct Scroll {
        var dx: CGFloat
        var dy: CGFloat
        var began: Bool
        var ended: Bool
        var isMomentum: Bool
        var isPrecise: Bool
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
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel]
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
        case .scrollWheel:
            // With natural scrolling the deltas already follow the fingers; otherwise flip them.
            let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
            mapped = .scroll(point, Scroll(
                dx: event.scrollingDeltaX * sign,
                dy: event.scrollingDeltaY * sign,
                began: event.phase.contains(.began) || event.phase.contains(.mayBegin),
                ended: event.phase.contains(.ended) || event.phase.contains(.cancelled),
                isMomentum: event.momentumPhase != [],
                isPrecise: event.hasPreciseScrollingDeltas
            ))
        default: return
        }
        for handler in handlers.values { handler(mapped) }
    }
}
