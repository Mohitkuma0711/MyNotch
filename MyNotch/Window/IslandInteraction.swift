import AppKit

/// Turns raw pointer events into island state changes:
/// hover → peek → (hover delay) → open; exit → (close delay) → close;
/// click outside → close; dragging a file toward the notch → open on the Tray tab;
/// two-finger swipes: down on the notch → open, up on the open island's top bar → close,
/// left/right on the closed notch → next/previous track.
@MainActor
final class IslandInteraction {
    private let model: IslandModel
    private let settings: AppSettings
    private let nowPlaying: NowPlayingService
    private var token: UUID?
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var dragChangeCount = -1
    private var isFileDrag = false
    private var swipe = CGVector.zero
    private var swipeFired = false
    /// Opened from the keyboard shortcut: stay open until the pointer visits and leaves, or a click lands outside.
    private var keyboardOpened = false
    /// Hidden (full-screen app on this display): ignore all pointer input.
    var isSuspended = false {
        didSet {
            guard isSuspended else { return }
            openTask?.cancel()
            cancelClose()
            model.close()
        }
    }
    /// When the island last opened; it never closes on hover-exit within `minOpenTime` of that.
    private var openedAt: TimeInterval = 0
    private let minOpenTime: TimeInterval = 0.35
    private var shakeXs: [(x: CGFloat, t: TimeInterval)] = []
    private var lastShakeOpen: TimeInterval = 0

    init(model: IslandModel, settings: AppSettings, nowPlaying: NowPlayingService) {
        self.model = model
        self.settings = settings
        self.nowPlaying = nowPlaying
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
        model.screenRect(for: model.expandedSize).insetBy(dx: -6, dy: -6)
    }

    /// Slightly larger than `openRect`: the pointer must clearly leave before the island closes,
    /// so jitter at the edge (or the opening animation) can't make it flap open/closed.
    private var stayOpenRect: CGRect {
        model.screenRect(for: model.expandedSize).insetBy(dx: -16, dy: -16)
    }

    /// Top bar of the open island (tabs and settings button). Swiping up here closes;
    /// swiping in the content below is left alone so lists still scroll.
    private var headerRect: CGRect {
        let rect = model.screenRect(for: model.expandedSize)
        let height = max(model.notchHeight, 28) + 8
        return CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height + 4)
    }

    // MARK: Events

    /// Keyboard shortcut: open (without the pointer being there) or close.
    func toggleFromKeyboard() {
        guard !isSuspended else { return }
        if model.isOpen {
            keyboardOpened = false
            closeNow()
        } else {
            keyboardOpened = true
            openNow()
            Haptics.tap()
        }
    }

    private func handle(_ event: PointerMonitor.Event) {
        guard !isSuspended else { return }
        switch event {
        case .moved(let p): pointerMoved(p)
        case .down(let p): mouseDown(p)
        case .dragged(let p): dragged(p)
        case .up: mouseUp()
        case .scroll(let p, let scroll): scrolled(p, scroll)
        }
    }

    // MARK: Swipe gestures

    private func scrolled(_ p: NSPoint, _ scroll: PointerMonitor.Scroll) {
        guard settings.swipeGestures, scroll.isPrecise, !scroll.isMomentum else { return }
        if scroll.began {
            swipe = .zero
            swipeFired = false
        }
        defer {
            if scroll.ended {
                swipe = .zero
                swipeFired = false
            }
        }
        guard !swipeFired else { return }

        let inZone = switch model.phase {
        case .closed, .peek: closedRect.insetBy(dx: -12, dy: -10).contains(p)
        case .open: headerRect.contains(p)
        }
        guard inZone else { return }

        swipe.dx += scroll.dx
        swipe.dy += scroll.dy
        let vertical = abs(swipe.dy) > 24 && abs(swipe.dy) > abs(swipe.dx) * 1.3
        let horizontal = abs(swipe.dx) > 40 && abs(swipe.dx) > abs(swipe.dy) * 1.3

        if model.isOpen {
            if vertical, swipe.dy < 0, !model.isHeld {
                fireSwipe()
                closeNow()
            }
        } else if vertical, swipe.dy > 0 {
            fireSwipe()
            openNow()
        } else if horizontal, nowPlaying.hasTrack {
            fireSwipe()
            if swipe.dx < 0 { nowPlaying.nextTrack() } else { nowPlaying.previousTrack() }
        }
    }

    private func fireSwipe() {
        swipeFired = true
        Haptics.tap()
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
            if stayOpenRect.contains(p) {
                keyboardOpened = false
                cancelClose()
            } else if keyboardOpened {
                return
            } else if closeTask == nil {
                scheduleClose()
            }
        }
    }

    private func mouseDown(_ p: NSPoint) {
        dragChangeCount = NSPasteboard(name: .drag).changeCount
        isFileDrag = false
        shakeXs.removeAll()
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
        if !openRect.contains(p), detectShake(p) {
            // Shaking a file anywhere on this display opens the tray, ready to catch it.
            guard model.display.frame.contains(p), !model.isOpen else { return }
            cancelClose()
            model.hold("drag")
            model.open(tab: settings.visibleTabs.contains(.tray) ? .tray : nil)
            Haptics.tap()
            return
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

    /// True when the last ~0.6 s of a file drag had at least 4 quick left/right reversals.
    private func detectShake(_ p: NSPoint) -> Bool {
        guard settings.shakeToOpen else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        shakeXs.append((p.x, now))
        shakeXs.removeAll { now - $0.t > 0.6 }
        guard shakeXs.count >= 6, now - lastShakeOpen > 1.5 else { return false }
        var reversals = 0
        var lastDirection: CGFloat = 0
        var anchor = shakeXs[0].x
        for sample in shakeXs.dropFirst() {
            let delta = sample.x - anchor
            guard abs(delta) > 25 else { continue }
            let direction: CGFloat = delta > 0 ? 1 : -1
            if lastDirection != 0, direction != lastDirection { reversals += 1 }
            lastDirection = direction
            anchor = sample.x
        }
        guard reversals >= 4 else { return false }
        lastShakeOpen = now
        shakeXs.removeAll()
        return true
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
        let delay = max(settings.hoverDelay, 0.05)
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.model.phase == .peek else { return }
            self.openNow()
        }
    }

    private func scheduleClose(after customDelay: TimeInterval? = nil) {
        closeTask?.cancel()
        let delay = max(customDelay ?? settings.closeDelay, 0.05)
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.closeTask = nil
            guard !self.model.isHeld, !self.stayOpenRect.contains(NSEvent.mouseLocation) else { return }
            let sinceOpen = ProcessInfo.processInfo.systemUptime - self.openedAt
            if sinceOpen < self.minOpenTime {
                // Just opened: try again once the minimum open time has passed.
                self.scheduleClose(after: self.minOpenTime - sinceOpen)
                return
            }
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
        if !model.isOpen { openedAt = ProcessInfo.processInfo.systemUptime }
        model.open()
    }

    private func closeNow() {
        openTask?.cancel()
        cancelClose()
        model.close()
    }
}
