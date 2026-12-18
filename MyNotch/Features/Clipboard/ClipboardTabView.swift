import SwiftUI

struct ClipboardTabView: View {
    @Environment(ClipboardService.self) private var clipboard
    @Environment(AppSettings.self) private var settings
    @State private var query = ""

    private var filtered: [ClipItem] {
        guard !query.isEmpty else { return clipboard.items }
        return clipboard.items.filter { $0.preview.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        if !settings.clipboardEnabled {
            TabPlaceholder(title: "Clipboard history is off", symbol: "doc.on.clipboard", message: "Turn it on in Settings → Clipboard")
        } else if clipboard.items.isEmpty {
            TabPlaceholder(title: "Nothing copied yet", symbol: "doc.on.clipboard", message: "Your last \(ClipboardService.limit) copies will appear here")
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                    TextField("Search", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                    Spacer()
                    Button("Clear") { withAnimation { clipboard.clear() } }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.07)))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { item in
                            ClipRow(item: item)
                        }
                    }
                }
            }
        }
    }
}

struct ClipRow: View {
    let item: ClipItem
    @Environment(ClipboardService.self) private var clipboard
    @State private var hovering = false

    private var justCopied: Bool { clipboard.lastCopiedID == item.id }

    var body: some View {
        Button {
            clipboard.copy(item)
        } label: {
            HStack(spacing: 8) {
                icon
                    .frame(width: 18, height: 18)
                if item.kind == .image, let image = NSImage(contentsOf: item.imageURL) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                Text(item.preview)
                    .font(.system(size: 11.5, design: item.kind == .text ? .default : .rounded))
                    .foregroundStyle(item.kind == .link ? Color.cyan : .white.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Text(justCopied ? "Copied" : item.date.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
                    .font(.system(size: 10, weight: justCopied ? .semibold : .regular))
                    .foregroundStyle(justCopied ? .green : .white.opacity(0.35))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(hovering ? 0.09 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy") { clipboard.copy(item) }
            if item.kind == .link, let url = URL(string: item.content.trimmingCharacters(in: .whitespacesAndNewlines)) {
                Button("Open Link") { NSWorkspace.shared.open(url) }
            }
            Divider()
            Button("Remove", role: .destructive) { clipboard.remove(item) }
        }
        .help("Click to copy")
    }

    @ViewBuilder private var icon: some View {
        if let bundleID = item.sourceBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private var symbol: String {
        switch item.kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .files: "doc"
        }
    }
}
