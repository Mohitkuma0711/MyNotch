import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Pinned apps, files, Apple Shortcuts and websites. Click to launch; drop apps or files to pin them.
struct LauncherTabView: View {
    let model: IslandModel
    @Environment(LauncherStore.self) private var launcher
    @State private var addingWebsite = false
    @State private var websiteDraft = ""
    @State private var websiteInvalid = false
    @State private var dropTargeted = false
    @FocusState private var websiteFocused: Bool

    private let rows = [GridItem(.fixed(54), spacing: 4), GridItem(.fixed(54), spacing: 4)]

    var body: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 4) {
                    ForEach(launcher.items) { item in
                        LauncherTile(item: item)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                    AddTile { showAddMenu() }
                }
                .padding(.horizontal, 2)
                .animation(.spring(response: 0.35, dampingFraction: 0.75), value: launcher.items)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.white.opacity(dropTargeted ? 0.55 : 0))
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                loadURLs(providers)
                return true
            }

            footer
                .frame(height: 18)
        }
        .onAppear { launcher.refreshShortcuts() }
    }

    @ViewBuilder private var footer: some View {
        if addingWebsite {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .foregroundStyle(.white.opacity(0.5))
                TextField("Website address, then Return", text: $websiteDraft)
                    .textFieldStyle(.plain)
                    .focused($websiteFocused)
                    .onSubmit(submitWebsite)
                    .onExitCommand(perform: cancelWebsite)
                if websiteInvalid {
                    Text("Not a web address")
                        .foregroundStyle(.orange)
                }
                Button("Cancel", action: cancelWebsite)
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .font(.system(size: 11))
            .onAppear { websiteFocused = true }
        } else {
            HStack {
                if let error = launcher.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text("Click to open · drop apps or files here to pin · right-click to edit")
                        .foregroundStyle(.white.opacity(0.4))
                }
                Spacer()
            }
            .font(.system(size: 10.5))
        }
    }

    // MARK: Adding

    private func showAddMenu() {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("App, File or Folder…", symbol: "folder.badge.plus") {
            // Let the menu finish closing before the modal panel starts.
            DispatchQueue.main.async { chooseFiles() }
        })
        menu.addItem(ClosureMenuItem("Website…", symbol: "globe") {
            websiteDraft = ""
            websiteInvalid = false
            addingWebsite = true
        })

        let shortcutsItem = NSMenuItem(title: "Shortcut", action: nil, keyEquivalent: "")
        shortcutsItem.image = NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: nil)
        let submenu = NSMenu()
        if !launcher.shortcutsAvailable {
            submenu.addItem(withTitle: "Shortcuts isn't available on this Mac", action: nil, keyEquivalent: "")
        } else if launcher.availableShortcuts.isEmpty {
            submenu.addItem(withTitle: "No shortcuts found", action: nil, keyEquivalent: "")
            submenu.addItem(ClosureMenuItem("Open Shortcuts", symbol: nil) {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
                    NSWorkspace.shared.openApplication(at: url, configuration: .init())
                }
            })
        } else {
            for name in launcher.availableShortcuts {
                let pinned = launcher.items.contains { $0.kind == .shortcut && $0.target == name }
                let item = ClosureMenuItem(name, symbol: nil) { launcher.addShortcut(named: name) }
                item.state = pinned ? .on : .off
                item.isEnabled = !pinned
                submenu.addItem(item)
            }
        }
        shortcutsItem.submenu = submenu
        menu.addItem(shortcutsItem)

        model.hold("menu")
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        model.release("menu")
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Pin"
        panel.message = "Choose apps, files or folders to pin in the notch"
        model.hold("picker")
        NSApp.activate()
        if panel.runModal() == .OK {
            withAnimation { launcher.add(urls: panel.urls) }
        }
        model.release("picker")
    }

    private func submitWebsite() {
        if launcher.addWebsite(websiteDraft) {
            addingWebsite = false
            websiteDraft = ""
        } else {
            websiteInvalid = true
        }
    }

    private func cancelWebsite() {
        addingWebsite = false
        websiteDraft = ""
        websiteInvalid = false
    }

    private func loadURLs(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    withAnimation { launcher.add(urls: [url]) }
                }
            }
        }
    }
}

private struct LauncherTile: View {
    let item: LauncherItem
    @Environment(LauncherStore.self) private var launcher
    @State private var hovering = false

    var body: some View {
        let missing = !launcher.exists(item)
        Button {
            launcher.launch(item)
        } label: {
            VStack(spacing: 3) {
                icon
                    .frame(width: 30, height: 30)
                    .overlay {
                        if launcher.running.contains(item.id) {
                            ProgressView().controlSize(.small)
                        }
                    }
                Text(item.name)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 66, height: 54)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(hovering ? 0.1 : 0))
            )
            .opacity(missing ? 0.35 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(missing)
        .onHover { hovering = $0 }
        .help(missing ? "\(item.name) was moved or deleted" : helpText)
        .contextMenu {
            Button(item.kind == .shortcut ? "Edit in Shortcuts" : item.kind == .website ? "Open" : "Show in Finder") {
                launcher.reveal(item)
            }
            Divider()
            Button("Move Left") { withAnimation { launcher.move(item, by: -1) } }
                .disabled(launcher.items.first == item)
            Button("Move Right") { withAnimation { launcher.move(item, by: 1) } }
                .disabled(launcher.items.last == item)
            Divider()
            Button("Unpin", role: .destructive) { withAnimation { launcher.remove(item) } }
        }
    }

    private var helpText: String {
        switch item.kind {
        case .app: "Open \(item.name)"
        case .file: item.target
        case .shortcut: "Run shortcut “\(item.name)”"
        case .website: item.target
        }
    }

    @ViewBuilder private var icon: some View {
        switch item.kind {
        case .app, .file:
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.target))
                .resizable()
                .interpolation(.high)
        case .shortcut:
            symbolIcon("square.stack.3d.up.fill", colors: [Color(red: 0.98, green: 0.36, blue: 0.47), Color(red: 0.42, green: 0.36, blue: 0.98)])
        case .website:
            symbolIcon("globe", colors: [Color(red: 0.2, green: 0.62, blue: 1), Color(red: 0.12, green: 0.36, blue: 0.86)])
        }
    }

    private func symbolIcon(_ name: String, colors: [Color]) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Image(systemName: name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(2)
    }
}

private struct AddTile: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(hovering ? 0.18 : 0.1)))
                Text("Add")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .frame(width: 66, height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovering = $0 }
        .help("Pin an app, file, folder, website or shortcut")
    }
}

/// NSMenuItem that runs a closure, for menus built in code.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, symbol: String?, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func fire() {
        handler()
    }
}
