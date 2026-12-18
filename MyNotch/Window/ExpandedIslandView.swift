import SwiftUI

/// Open state: tab bar in the "shoulders" either side of the camera, content below.
struct ExpandedIslandView: View {
    @Bindable var model: IslandModel
    let namespace: Namespace.ID
    @Environment(AppSettings.self) private var settings
    @Environment(ApprovalCenter.self) private var approvals
    @Environment(MirrorService.self) private var mirror
    @Namespace private var tabNamespace

    private var currentTab: IslandTab {
        settings.visibleTabs.contains(model.tab) ? model.tab : (settings.visibleTabs.first ?? .home)
    }

    var body: some View {
        VStack(spacing: 6) {
            header
                .frame(height: max(model.notchHeight, 28))
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { model.wantsTall = mirrorIsShowing }
        .onChange(of: mirrorIsShowing) { _, tall in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { model.wantsTall = tall }
        }
        .onDisappear { model.wantsTall = false }
    }

    /// The camera mirror gets a taller island with a square preview.
    private var mirrorIsShowing: Bool {
        approvals.current == nil && currentTab == .mirror && (mirror.state == .running || mirror.state == .starting)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(settings.visibleTabs) { tab in
                    tabButton(tab)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .frame(width: model.display.hasNotch ? model.notchWidth : 0)

            HStack(spacing: 10) {
                Button {
                    SettingsWindowController.shared.show()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func tabButton(_ tab: IslandTab) -> some View {
        let selected = tab == currentTab
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.tab = tab }
        } label: {
            Image(systemName: tab.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selected ? .black : .white.opacity(0.65))
                .frame(width: 30, height: 22)
                .background {
                    if selected {
                        Capsule()
                            .fill(.white.opacity(0.92))
                            .matchedGeometryEffect(id: "tabHighlight", in: tabNamespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tab.title)
    }

    @ViewBuilder private var content: some View {
        if let request = approvals.current {
            ApprovalCardView(request: request)
        } else {
            tabContent
        }
    }

    @ViewBuilder private var tabContent: some View {
        switch currentTab {
        case .home:
            HomeTabView(namespace: namespace)
        case .tray:
            TrayTabView(model: model)
        case .calendar:
            CalendarTabView()
        case .clipboard:
            ClipboardTabView()
        case .focus:
            FocusTabView()
        case .mirror:
            MirrorTabView()
        }
    }
}

struct TabPlaceholder: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.35))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
