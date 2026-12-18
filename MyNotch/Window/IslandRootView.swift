import SwiftUI

/// Root of every island window. The window is fixed-size and transparent;
/// only this shape grows and shrinks.
struct IslandRootView: View {
    @Bindable var model: IslandModel
    @Environment(AppSettings.self) private var settings
    @Environment(TrayStore.self) private var tray
    @Namespace private var namespace

    var body: some View {
        island
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .preferredColorScheme(.dark)
    }

    private var island: some View {
        let size = model.currentSize
        let shape = IslandShape(shoulder: model.shoulder, corner: model.corner)
        return ZStack(alignment: .top) {
            IslandBackground(style: settings.style, isOpen: model.isOpen)
            Group {
                if model.isOpen {
                    ExpandedIslandView(model: model, namespace: namespace)
                        .transition(
                            .asymmetric(
                                insertion: .opacity
                                    .combined(with: .scale(scale: 0.94, anchor: .top))
                                    .animation(.easeOut(duration: 0.24).delay(0.06)),
                                removal: .opacity.animation(.easeIn(duration: 0.1))
                            )
                        )
                } else {
                    ClosedIslandView(model: model, namespace: namespace)
                        .transition(.opacity.animation(.easeInOut(duration: 0.16)))
                }
            }
            .padding(.horizontal, model.shoulder)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .contentShape(shape)
        .overlay {
            shape
                .stroke(Color.accentColor.opacity(model.dropTargeted ? 0.9 : 0), lineWidth: 2)
                .animation(.easeOut(duration: 0.15), value: model.dropTargeted)
        }
        .shadow(color: .black.opacity(model.isOpen ? 0.55 : 0), radius: 18, y: 8)
        .onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
            tray.add(providers: providers)
            model.open(tab: .tray)
            return true
        }
        .contextMenu {
            Button("Settings…") { SettingsWindowController.shared.show() }
            Button("Quit MyNotch") { NSApp.terminate(nil) }
        }
    }
}

/// Black to blend with the hardware notch; optional frosted glass while open.
struct IslandBackground: View {
    let style: IslandStyle
    let isOpen: Bool

    var body: some View {
        ZStack {
            Color.black
            if style == .glass, isOpen {
                VisualEffectBackground(material: .hudWindow)
                    .overlay(Color.black.opacity(0.28))
                    .overlay(alignment: .top) {
                        // Keep the strip under the camera housing solid black.
                        Color.black.frame(height: 34).blur(radius: 10).padding(.horizontal, 120)
                    }
                    .transition(.opacity)
            }
        }
        .padding(-40) // Spring overshoot never reveals an edge.
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}
