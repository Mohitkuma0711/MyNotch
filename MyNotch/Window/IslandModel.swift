import SwiftUI

/// State of one island (one per display).
@MainActor
@Observable
final class IslandModel {
    enum Phase: Equatable {
        case closed, peek, open
    }

    /// Open size comes from Settings → General → Island size (clamped so it fits the fixed window).
    static var openSize: CGSize {
        CGSize(width: AppSettings.shared.openWidth, height: AppSettings.shared.openHeight)
    }
    /// Taller open island used while the camera mirror is on (square preview).
    static var tallOpenSize: CGSize { CGSize(width: openSize.width, height: 420) }
    /// The window never resizes; it leaves room for the largest island, spring overshoot and shadow.
    static let windowSize = CGSize(width: 760, height: 480)
    static let closedShoulder: CGFloat = 6
    static let openShoulder: CGFloat = 14

    var display: DisplayInfo
    private(set) var phase: Phase = .closed { didSet { if phase != oldValue { onStateChange?() } } }
    var tab: IslandTab = .home { didSet { if tab != oldValue { onStateChange?() } } }
    /// Width of each side "wing" of the closed island, driven by live activities.
    var closedWingWidth: CGFloat = 0
    var dropTargeted = false
    /// Set while content (the mirror) wants the taller island.
    var wantsTall = false
    private(set) var holds: Set<String> = []

    @ObservationIgnored var onStateChange: (() -> Void)?
    @ObservationIgnored var onHoldsReleased: (() -> Void)?

    init(display: DisplayInfo) {
        self.display = display
    }

    // MARK: Geometry

    var isOpen: Bool { phase == .open }
    var isHeld: Bool { !holds.isEmpty }
    var notchWidth: CGFloat { display.closedSize.width }
    var notchHeight: CGFloat { display.closedSize.height }

    var shoulder: CGFloat { isOpen ? Self.openShoulder : Self.closedShoulder }
    var corner: CGFloat {
        if isOpen { return 28 }
        return display.hasNotch ? 10 : min(12, notchHeight / 2)
    }

    var closedSize: CGSize {
        CGSize(width: notchWidth + 2 * Self.closedShoulder + 2 * closedWingWidth, height: notchHeight)
    }

    var currentSize: CGSize {
        switch phase {
        case .closed: closedSize
        case .peek: CGSize(width: closedSize.width + 16, height: notchHeight + 6)
        case .open: expandedSize
        }
    }

    var expandedSize: CGSize { wantsTall ? Self.tallOpenSize : Self.openSize }

    /// Rect of an island of `size` in global screen coordinates (origin bottom-left).
    func screenRect(for size: CGSize) -> CGRect {
        CGRect(x: display.frame.midX - size.width / 2, y: display.frame.maxY - size.height, width: size.width, height: size.height)
    }

    // MARK: Transitions

    func open(tab: IslandTab? = nil) {
        if let tab { self.tab = tab }
        guard phase != .open else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.74)) { phase = .open }
    }

    func close() {
        guard phase != .closed else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { phase = .closed }
    }

    func peek() {
        guard phase == .closed else { return }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.62)) { phase = .peek }
    }

    func unpeek() {
        guard phase == .peek else { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { phase = .closed }
    }

    // MARK: Holds (keep open while dragging, sharing, approving…)

    func hold(_ reason: String) {
        holds.insert(reason)
    }

    func release(_ reason: String) {
        if holds.remove(reason) != nil, holds.isEmpty { onHoldsReleased?() }
    }
}
