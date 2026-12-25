import SwiftUI
import UniformTypeIdentifiers

struct TrayTabView: View {
    let model: IslandModel
    @Environment(TrayStore.self) private var tray
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Group {
                    if tray.items.isEmpty {
                        emptyState
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(tray.items) { item in
                                    TrayItemTile(item: item, model: model)
                                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                                }
                            }
                            .padding(.vertical, 2)
                            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: tray.items)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                AirDropZone(model: model)
                    .frame(width: 96)
            }
            footer
        }
    }

    private var emptyState: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .foregroundStyle(.white.opacity(model.dropTargeted ? 0.6 : 0.2))
            .overlay {
                VStack(spacing: 4) {
                    Image(systemName: tray.importing > 0 ? "arrow.down.circle" : "tray.and.arrow.down")
                        .font(.system(size: 20, weight: .medium))
                        .symbolEffect(.pulse, isActive: tray.importing > 0)
                    Text("Drop files here")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.5))
            }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let error = tray.conversionError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            } else {
                Text(tray.items.isEmpty ? "Files stay \(retentionText)" : "\(tray.items.count) item\(tray.items.count == 1 ? "" : "s") · kept \(retentionText) · right-click to convert")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.4))
            }
            Spacer()
            if !tray.items.isEmpty {
                Button("AirDrop All") {
                    ShareController.shared.airDrop(tray.items.map(\.url), from: model)
                }
                Button("Clear") {
                    withAnimation { tray.clear() }
                }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(.white.opacity(0.7))
    }

    private var retentionText: String {
        let hours = settings.trayRetentionHours
        if hours <= 0 { return "until cleared" }
        if hours < 24 { return "for \(Int(hours)) h" }
        let days = Int(hours / 24)
        return "for \(days) day\(days == 1 ? "" : "s")"
    }
}

struct TrayItemTile: View {
    let item: TrayItem
    let model: IslandModel
    @Environment(TrayStore.self) private var tray
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let image = tray.thumbnails[item.id] {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "doc").font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                    }
                }
                .frame(width: 54, height: 54)
                .overlay {
                    if tray.converting.contains(item.id) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.55))
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .padding(4)

                if hovering {
                    Button {
                        withAnimation { tray.remove(item) }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            Text(item.fileName)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(width: 72)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(hovering ? 0.08 : 0)))
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { self.hovering = hovering } }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(item.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("AirDrop") { ShareController.shared.airDrop([item.url], from: model) }
            ShareLink("Share…", item: item.url)
            let targets = FileConverter.targets(for: item.url)
            if !targets.isEmpty {
                Menu("Convert to") {
                    ForEach(targets) { format in
                        Button(format.title) { tray.convert(item, to: format) }
                    }
                }
            }
            Divider()
            Button("Remove", role: .destructive) { tray.remove(item) }
        }
        .help(item.fileName + " · " + ByteCountFormatter.string(fromByteCount: item.byteCount, countStyle: .file))
    }
}

/// Drop files here to AirDrop them straight away (without storing); click to AirDrop the whole tray.
struct AirDropZone: View {
    let model: IslandModel
    @Environment(TrayStore.self) private var tray
    @State private var targeted = false

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(targeted ? Color.blue.opacity(0.35) : Color.white.opacity(0.06))
            .overlay {
                VStack(spacing: 5) {
                    Image(systemName: "dot.radiowaves.up.forward")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(targeted ? .white : .blue)
                        .symbolEffect(.variableColor.iterative, isActive: targeted)
                    Text("AirDrop")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .scaleEffect(targeted ? 1.04 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: targeted)
            .contentShape(Rectangle())
            .onTapGesture {
                ShareController.shared.airDrop(tray.items.map(\.url), from: model)
            }
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                Task {
                    var urls: [URL] = []
                    for provider in providers {
                        if let url = await provider.fileURL() { urls.append(url) }
                    }
                    ShareController.shared.airDrop(urls, from: model)
                }
                return true
            }
            .help("Drop files to AirDrop them")
    }
}

extension NSItemProvider {
    func fileURL() async -> URL? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url?.isFileURL == true ? url : nil)
            }
        }
    }
}
