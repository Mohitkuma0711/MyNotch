import Foundation
import SwiftUI

/// Watches ~/Downloads for in-progress browser downloads (Safari `.download`, Chrome/Edge/Arc/Brave
/// `.crdownload`, Firefox `.part`) and shows their progress in the closed island.
/// Opt-in: the first read of ~/Downloads makes macOS ask for permission.
@MainActor
@Observable
final class DownloadMonitor {
    struct Download: Identifiable, Equatable {
        let id: String
        let name: String
        var bytes: Int64
        var total: Int64?

        var fraction: Double? {
            guard let total, total > 0 else { return nil }
            return min(1, Double(bytes) / Double(total))
        }
    }

    private(set) var downloads: [Download] = []

    @ObservationIgnored private let activities: ActivityCenter
    @ObservationIgnored private let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    @ObservationIgnored private var source: DispatchSourceFileSystemObject?
    @ObservationIgnored private var poll: Timer?
    @ObservationIgnored private static let partialExtensions: Set<String> = ["download", "crdownload", "part"]

    init(activities: ActivityCenter) {
        self.activities = activities
    }

    /// The download shown in the closed island: the one furthest from done.
    var primary: Download? {
        downloads.min { ($0.fraction ?? 0) < ($1.fraction ?? 0) }
    }

    func start() {
        guard source == nil else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scan() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        scan()
    }

    func stop() {
        source?.cancel()
        source = nil
        poll?.invalidate()
        poll = nil
        downloads = []
    }

    private func scan() {
        let fm = FileManager.default
        let entries = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey])) ?? []
        var found: [Download] = []
        for url in entries where Self.partialExtensions.contains(url.pathExtension.lowercased()) {
            let finalName = url.deletingPathExtension().lastPathComponent
            if url.pathExtension.lowercased() == "download" {
                // Safari: a bundle holding the partial file plus an Info.plist with progress.
                let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist"))
                let total = (info?["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value
                let soFar = (info?["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value
                found.append(Download(id: url.path, name: finalName, bytes: soFar ?? Self.size(of: url), total: total))
            } else {
                found.append(Download(id: url.path, name: finalName, bytes: Self.size(of: url), total: nil))
            }
        }

        // Anything that vanished while its finished file now exists has completed.
        let foundIDs = Set(found.map(\.id))
        for old in downloads where !foundIDs.contains(old.id) {
            if fm.fileExists(atPath: folder.appendingPathComponent(old.name).path) {
                activities.post(.downloaded(name: old.name), duration: 3)
            }
        }

        if found != downloads {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { downloads = found }
        }
        // Sizes change without directory events, so poll while something is downloading.
        if found.isEmpty {
            poll?.invalidate()
            poll = nil
        } else if poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.scan() }
            }
        }
    }

    private static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        if !isDirectory.boolValue {
            return (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }.map(Int64.init) ?? 0
        }
        var total: Int64 = 0
        if let items = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let item as URL in items {
                total += Int64((try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }
}

/// Closed-state wings for an active download.
struct DownloadWings {
    struct Leading: View {
        let download: DownloadMonitor.Download
        var body: some View {
            ZStack {
                Circle().stroke(.white.opacity(0.2), lineWidth: 2)
                if let fraction = download.fraction {
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.5), value: fraction)
                }
                Image(systemName: "arrow.down")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(.blue)
            }
            .frame(width: 16, height: 16)
            .padding(.leading, 9)
            .help(download.name)
        }
    }

    struct Trailing: View {
        let download: DownloadMonitor.Download
        var body: some View {
            Text(download.fraction.map { "\(Int($0 * 100))%" } ?? ByteCountFormatter.string(fromByteCount: download.bytes, countStyle: .file))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.blue)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.trailing, 8)
                .contentTransition(.numericText())
        }
    }
}
