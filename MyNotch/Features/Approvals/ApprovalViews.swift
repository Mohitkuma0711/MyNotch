import SwiftUI

/// Shown in place of the tab content while a Claude Code request is pending.
struct ApprovalCardView: View {
    let request: ApprovalRequest
    @Environment(ApprovalCenter.self) private var approvals

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: request.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(.orange.opacity(0.18)))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Claude Code wants to use \(request.displayToolName)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(request.projectName + (request.cwd.map { " · " + $0 } ?? ""))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if approvals.pending.count > 1 {
                    Text("1 of \(approvals.pending.count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.white.opacity(0.1)))
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.summary)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.92))
                        .textSelection(.enabled)
                    if let detail = request.detail {
                        Text(detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.07)))

            HStack(spacing: 8) {
                Button("Ask in Terminal") { approvals.deferToTerminal(request) }
                    .buttonStyle(CapsuleButtonStyle(tint: .white.opacity(0.7)))
                    .help("Let Claude Code show its normal prompt")
                Spacer()
                Button {
                    approvals.deny(request)
                } label: {
                    Label("Deny", systemImage: "xmark")
                }
                .buttonStyle(CapsuleButtonStyle(tint: Color(red: 1, green: 0.4, blue: 0.38), filled: true))
                Button {
                    approvals.approve(request)
                } label: {
                    Label("Approve", systemImage: "checkmark")
                }
                .buttonStyle(CapsuleButtonStyle(tint: .green, filled: true))
            }
            .font(.system(size: 11.5, weight: .semibold))
        }
        .id(request.id)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
    }
}

/// Closed-state wings while requests are waiting.
struct ApprovalWings {
    struct Leading: View {
        var body: some View {
            Image(systemName: "exclamationmark.bubble.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
                .symbolEffect(.pulse)
                .padding(.leading, 8)
        }
    }

    struct Trailing: View {
        let count: Int
        var body: some View {
            Text("\(count)")
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(.orange)
                .padding(.trailing, 10)
        }
    }
}
