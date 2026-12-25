import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct TrayItem: Codable, Identifiable, Equatable {
    let id: UUID
    let fileName: String
    let byteCount: Int64
    let addedAt: Date

    var url: URL {
        TrayStore.storage.appendingPathComponent(id.uuidString, isDirectory: true).appendingPathComponent(fileName)
    }
}

/// Files dropped on the island. Each is *copied* into Application Support so the tray keeps
/// working even if the original moves; items expire after the configured retention period.
@MainActor
@Observable
final class TrayStore {
    nonisolated static let storage = AppPaths.directory("Tray")
    private static let indexURL = AppPaths.file("tray.json")

    private(set) var items: [TrayItem] = []
    private(set) var thumbnails: [UUID: NSImage] = [:]
    private(set) var importing = 0
    /// Items currently being converted, and the last conversion error (cleared on the next success).
    private(set) var converting: Set<UUID> = []
    private(set) var conversionError: String?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var timer: Timer?

    init(settings: AppSettings) {
        self.settings = settings
        items = JSONStore.load([TrayItem].self, from: Self.indexURL) ?? []
    }

    func start() {
        purge()
        items.forEach(makeThumbnail)
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.purge() }
        }
    }

    func stop() {
        timer?.invalidate()
    }

    // MARK: Adding

    func add(providers: [NSItemProvider]) {
        importing += 1
        Task {
            var urls: [URL] = []
            for provider in providers {
                if let url = await Self.loadFileURL(provider) { urls.append(url) }
            }
            importing -= 1
            add(urls: urls)
        }
    }

    func add(urls: [URL]) {
        guard !urls.isEmpty else { return }
        importing += 1
        Task.detached(priority: .userInitiated) {
            var added: [TrayItem] = []
            for source in urls {
                let item = TrayItem(
                    id: UUID(),
                    fileName: source.lastPathComponent,
                    byteCount: Self.byteCount(of: source),
                    addedAt: Date()
                )
                do {
                    try FileManager.default.createDirectory(at: item.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: source, to: item.url)
                    added.append(item)
                } catch {
                    NSLog("MyNotch tray: failed to copy \(source.path): \(error.localizedDescription)")
                }
            }
            let newItems = added
            await MainActor.run {
                self.importing -= 1
                self.items.insert(contentsOf: newItems, at: 0)
                self.save()
                newItems.forEach(self.makeThumbnail)
            }
        }
    }

    nonisolated private static func loadFileURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url?.isFileURL == true ? url : nil)
            }
        }
    }

    nonisolated private static func byteCount(of url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        return Int64(values?.fileSize ?? 0)
    }

    // MARK: Converting

    /// Converts a tray file; the results are added to the tray next to it.
    func convert(_ item: TrayItem, to format: ConversionFormat) {
        guard !converting.contains(item.id) else { return }
        converting.insert(item.id)
        conversionError = nil
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("MyNotchConvert-\(UUID().uuidString)", isDirectory: true)
        Task {
            defer { converting.remove(item.id) }
            do {
                try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
                let outputs = try await FileConverter.convert(item.url, to: format, in: scratch)
                add(urls: outputs)
                // add(urls:) copies in the background; clean up the scratch copy afterwards.
                Task.detached {
                    try? await Task.sleep(for: .seconds(30))
                    try? FileManager.default.removeItem(at: scratch)
                }
            } catch {
                conversionError = "\(item.fileName): \(error.localizedDescription)"
                try? FileManager.default.removeItem(at: scratch)
            }
        }
    }

    // MARK: Removing

    func remove(_ item: TrayItem) {
        try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent())
        items.removeAll { $0.id == item.id }
        thumbnails[item.id] = nil
        save()
    }

    func clear() {
        items.forEach { try? FileManager.default.removeItem(at: $0.url.deletingLastPathComponent()) }
        items.removeAll()
        thumbnails.removeAll()
        save()
    }

    /// Drops items that expired or whose file was dragged out (moved) by Finder.
    func purge() {
        let retention = settings.trayRetentionHours * 3600
        let now = Date()
        let expired = items.filter { item in
            !FileManager.default.fileExists(atPath: item.url.path)
                || (retention > 0 && now.timeIntervalSince(item.addedAt) > retention)
        }
        expired.forEach(remove)
    }

    private func save() {
        JSONStore.save(items, to: Self.indexURL)
    }

    // MARK: Thumbnails

    private func makeThumbnail(_ item: TrayItem) {
        let url = item.url
        thumbnails[item.id] = NSWorkspace.shared.icon(forFile: url.path)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 112, height: 112), scale: 2, representationTypes: .thumbnail)
        Task {
            if let thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                self.thumbnails[item.id] = thumbnail.nsImage
            }
        }
    }
}

/// AirDrop / share helper that keeps the island open while the system UI is up.
@MainActor
final class ShareController: NSObject, NSSharingServiceDelegate {
    static let shared = ShareController()
    private weak var model: IslandModel?

    func airDrop(_ urls: [URL], from model: IslandModel?) {
        guard !urls.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            NSSound.beep()
            return
        }
        self.model = model
        model?.hold("share")
        service.delegate = self
        NSApp.activate()
        service.perform(withItems: urls)
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        Task { @MainActor in self.finish() }
    }

    private func finish() {
        model?.release("share")
        model = nil
    }
}
