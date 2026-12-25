import SwiftUI

/// Album art with a placeholder; shared between closed wings and the Home card via matchedGeometryEffect.
struct ArtworkView: View {
    let image: NSImage?
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// A lightweight, procedurally animated level meter (no audio capture required).
struct AudioBars: View {
    let isPlaying: Bool
    let color: Color
    var barCount = 4
    var maxHeight: CGFloat = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<barCount, id: \.self) { i in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: height(for: i, at: t))
                }
            }
            .frame(height: maxHeight)
        }
    }

    private func height(for index: Int, at t: TimeInterval) -> CGFloat {
        guard isPlaying else { return 3 }
        let i = Double(index)
        let primary = 0.5 + 0.5 * sin(t * (5.1 + i * 1.7) + i * 1.9)
        let secondary = 0.6 + 0.4 * sin(t * (2.3 + i * 0.9) + i * 0.7)
        return max(3, maxHeight * CGFloat(primary * secondary))
    }
}

/// Large Now Playing card for the Home tab.
struct NowPlayingCard: View {
    let namespace: Namespace.ID
    @Environment(NowPlayingService.self) private var player

    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                ArtworkView(image: player.artwork, cornerRadius: 14)
                    .matchedGeometryEffect(id: "artwork", in: namespace)
                    .frame(width: 92, height: 92)
                    .shadow(color: player.accent.opacity(player.isPlaying ? 0.35 : 0), radius: 12)
                if let icon = player.appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 24, height: 24)
                        .offset(x: 6, y: 6)
                }
            }
            .onTapGesture { player.openPlayerApp() }
            .help("Open player")

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.hasTrack ? player.title : "Nothing playing")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        if player.hasTrack {
                            LyricLine(fallback: player.artist)
                        } else {
                            Text("Play something in Music, Spotify or your browser")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 6)
                    AudioBars(isPlaying: player.isPlaying, color: player.accent, barCount: 5, maxHeight: 14)
                        .matchedGeometryEffect(id: "bars", in: namespace)
                }
                ProgressScrubber()
                    .opacity(player.hasTrack && player.duration > 0 ? 1 : 0.3)
                    .disabled(!player.hasTrack || player.duration <= 0)
                TransportControls()
            }
        }
    }
}

struct ProgressScrubber: View {
    @Environment(NowPlayingService.self) private var player
    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(player.duration, 0.001)
            let elapsed = dragFraction.map { $0 * duration } ?? player.elapsed(at: context.date)
            let fraction = min(max(elapsed / duration, 0), 1)
            VStack(spacing: 3) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16))
                        Capsule()
                            .fill(player.accent)
                            .frame(width: geo.size.width * fraction)
                    }
                    .frame(height: dragFraction == nil ? 4 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                dragFraction = min(max(value.location.x / geo.size.width, 0), 1)
                            }
                            .onEnded { _ in
                                if let dragFraction { player.seek(to: dragFraction * duration) }
                                dragFraction = nil
                            }
                    )
                }
                .frame(height: 10)
                HStack {
                    Text(Self.format(elapsed))
                    Spacer()
                    Text("-" + Self.format(max(0, player.duration - elapsed)))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
            }
            .animation(.easeOut(duration: 0.15), value: dragFraction == nil)
        }
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let s = Int(seconds.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct TransportControls: View {
    @Environment(NowPlayingService.self) private var player

    var body: some View {
        HStack(spacing: 22) {
            button("backward.fill", size: 14) { player.previousTrack() }
            button(player.isPlaying ? "pause.fill" : "play.fill", size: 20) { player.togglePlayPause() }
                .contentTransition(.symbolEffect(.replace))
            button("forward.fill", size: 14) { player.nextTrack() }
        }
        .frame(maxWidth: .infinity)
    }

    private func button(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Closed-state wings: artwork on the left, level meter on the right.
struct NowPlayingWings {
    struct Leading: View {
        let namespace: Namespace.ID
        @Environment(NowPlayingService.self) private var player

        var body: some View {
            ArtworkView(image: player.artwork, cornerRadius: 5)
                .matchedGeometryEffect(id: "artwork", in: namespace)
                .frame(width: 20, height: 20)
                .padding(.leading, 6)
        }
    }

    struct Trailing: View {
        let namespace: Namespace.ID
        @Environment(NowPlayingService.self) private var player

        var body: some View {
            AudioBars(isPlaying: player.isPlaying, color: player.accent)
                .matchedGeometryEffect(id: "bars", in: namespace)
                .padding(.trailing, 8)
        }
    }
}
