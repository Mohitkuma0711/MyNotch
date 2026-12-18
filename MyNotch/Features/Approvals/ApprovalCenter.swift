import AppKit
import SwiftUI

/// Pending Claude Code permission requests, answered from the notch.
@MainActor
@Observable
final class ApprovalCenter {
    private(set) var pending: [ApprovalRequest] = []
    private(set) var isListening = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var server: ApprovalServer?
    /// Called when the queue goes from empty to non-empty (true) or back (false).
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
    }

    var current: ApprovalRequest? { pending.first }

    func start() {
        let server = ApprovalServer(
            onRequest: { [weak self] in self?.receive($0) },
            onWithdraw: { [weak self] in self?.withdraw($0) }
        )
        self.server = server
        server.start()
        isListening = server.isListening
    }

    func stop() {
        server?.stop()
        isListening = false
    }

    func approve(_ request: ApprovalRequest) {
        answer(request, decision: "allow")
    }

    func deny(_ request: ApprovalRequest) {
        answer(request, decision: "deny", message: "The user denied this in MyNotch.")
    }

    /// Hand the decision back to Claude Code's own terminal prompt.
    func deferToTerminal(_ request: ApprovalRequest) {
        answer(request, decision: "ask")
    }

    private func answer(_ request: ApprovalRequest, decision: String, message: String? = nil) {
        server?.reply(to: request.id, decision: decision, message: message)
        remove(request.id)
        Haptics.tap()
    }

    private func receive(_ request: ApprovalRequest) {
        guard settings.approvalsEnabled else {
            server?.reply(to: request.id, decision: "ask")
            return
        }
        let wasEmpty = pending.isEmpty
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { pending.append(request) }
        if wasEmpty { onActiveChange?(true) }
        NSSound(named: NSSound.Name("Tink"))?.play()
    }

    private func withdraw(_ id: String) {
        remove(id)
    }

    private func remove(_ id: String) {
        guard pending.contains(where: { $0.id == id }) else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { pending.removeAll { $0.id == id } }
        if pending.isEmpty { onActiveChange?(false) }
    }
}
