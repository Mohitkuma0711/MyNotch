import AVFoundation
import SwiftUI

struct MirrorTabView: View {
    @Environment(MirrorService.self) private var mirror

    var body: some View {
        ZStack {
            if mirror.state != .running && mirror.state != .starting {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.white.opacity(0.06))
            }

            switch mirror.state {
            case .running, .starting:
                CameraPreview(session: mirror.session)
                    .scaleEffect(x: -1, y: 1) // mirror image
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button {
                            mirror.stop()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(.black.opacity(0.55)))
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .help("Turn camera off")
                    }
                    .overlay {
                        if mirror.state == .starting {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            case .idle:
                Button {
                    mirror.start()
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "person.crop.square")
                            .font(.system(size: 24, weight: .medium))
                        Text("Show Mirror")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Camera turns off when the island closes")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
            case .denied:
                VStack(spacing: 8) {
                    Text("Camera access is off for MyNotch.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                    Button("Open Privacy Settings") { mirror.openPrivacySettings() }
                        .buttonStyle(CapsuleButtonStyle(tint: .white))
                }
            case .unavailable:
                TabPlaceholder(title: "No camera found", symbol: "video.slash", message: "Connect a camera or open the lid")
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: mirror.state)
        .onDisappear { mirror.stop() }
    }
}

/// Hosts an `AVCaptureVideoPreviewLayer`.
struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
