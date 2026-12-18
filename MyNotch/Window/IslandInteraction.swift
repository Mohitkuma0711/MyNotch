import AppKit

/// Turns raw pointer events into island state changes:
/// hover → peek → (hover delay) → open; exit → (close delay) → close;
/// click outside → close; dragging a file toward the notch → open on the Tray tab.
@MainActor
final class IslandInteraction {
    private let model: IslandModel
    private let settings: AppSettings
    private var token: UUID?
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var dragChangeCount = -1
    private var isFileDrag = false

    init(model: IslandModel, settings: AppSettings) {
        self.model = model
        self.settings = settings
        token = PointerMonitor.shared.add { [weak self] event in self?.handle(event) }
        model.onHoldsReleased = { [weak self] in self?.reevaluate() }
    }

    func invalidate() {
        if let token { PointerMonitor.shared.remove(token) }
        token = nil
        openTask?.cancel()
        closeTask?.cancel()
    }

    // MARK: Hit areas

    private var closedRect: CGRect {
        model.screenRect(for: model.closedSize).insetBy(dx: -4, dy: -4)
    }

    private var openRect: CGRect {
        model.screenRect(for: IslandModel.openSize).insetBy(dx: -6, dy: -6)
    }

    // MARK: Events

    private func handle(_ event: PointerMonitor.Event) {
        switch event {
        case .moved(let p): pointerMoved(p)
        case .down(let p): mouseDown(p)
        case .dragged(let p): dragged(p)
        case .up: mouseUp()
        }
    }

    private func pointerMoved(_ p: NSPoint) {
        switch model.phase {
        case .closed:
            guard closedRect.contains(p) else { return }
            model.peek()
            Haptics.tap()
            if settings.openOnHover { scheduleOpen() }
        case .peek:
            if !closedRect.insetBy(dx: -8, dy: -8).contains(p) {
                openTask?.cancel()
                model.unpeek()
            }
        case .open:
            if openRect.contains(p) {
                cancelClose()
            } else if closeTask == nil {
                scheduleClose()
            }
        }
    }

    private func mouseDown(_ p: NSPoint) {
        dragChangeCount = NSPasteboard(name: .drag).changeCount
        isFileDrag = false
        if !model.isOpen, closedRect.contains(p) {
            openNow()
        } else if model.isOpen, !openRect.contains(p), !model.isHeld {
            closeNow()
        }
    }

    private func dragged(_ p: NSPoint) {
        if !isFileDrag {
            let pasteboard = NSPasteboard(name: .drag)
            guard pasteboard.changeCount != dragChangeCount,
                  pasteboard.types?.contains(.fileURL) == true else { return }
            isFileDrag = true
        }
        guard openRect.contains(p) else { return }
        cancelClose()
        model.hold("drag")
        if !model.isOpen {
            openTask?.cancel()
            model.open(tab: settings.visibleTabs.contains(.tray) ? .tray : nil)
            Haptics.tap()
        }
    }

    private func mouseUp() {
        guard isFileDrag else { return }
        isFileDrag = false
        // Let the drop land before we consider closing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.model.release("drag")
        }
    }

    /// Called when the last hold is released: close if the pointer has already left.
    private func reevaluate() {
        guard model.isOpen, !openRect.contains(NSEvent.mouseLocation) else { return }
        scheduleClose()
    }

    // MARK: Timers

    private func scheduleOpen() {
        openTask?.cancel()
        let delay = settings.hoverDelay
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.model.phase == .peek else { return }
            self.openNow()
        }
    }

    private func scheduleClose() {
        closeTask?.cancel()
        let delay = settings.closeDelay
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.closeTask = nil
            guard !self.model.isHeld, !self.openRect.contains(NSEvent.mouseLocation) else { return }
            self.model.close()
        }
    }

    private func cancelClose() {
        closeTask?.cancel()
        closeTask = nil
    }

    private func openNow() {
        openTask?.cancel()
        cancelClose()
        model.open()
    }

    private func closeNow() {
        openTask?.cancel()
        cancelClose()
        model.close()
    }
}
