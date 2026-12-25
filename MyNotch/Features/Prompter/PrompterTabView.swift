import SwiftUI

/// Teleprompter script and reading state. The script persists in Application Support (prompter.json).
@MainActor
@Observable
final class PrompterStore {
    private struct Saved: Codable {
        var script: String
        var speed: Double
        var fontSize: Double
    }

    var script: String { didSet { scheduleSave() } }
    /// Points per second.
    var speed: Double { didSet { scheduleSave() } }
    var fontSize: Double { didSet { scheduleSave() } }
    private(set) var isPlaying = false
    /// Scroll position, in points, as of `anchorDate`.
    private(set) var anchorOffset: Double = 0
    private(set) var anchorDate = Date()

    @ObservationIgnored private static let fileURL = AppPaths.file("prompter.json")
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init() {
        let saved = JSONStore.load(Saved.self, from: Self.fileURL)
        script = saved?.script ?? "Paste your script here.\n\nPress play and the text scrolls right under your camera, so you can read while looking at the lens."
        speed = saved?.speed ?? 22
        fontSize = saved?.fontSize ?? 17
    }

    func offset(at date: Date) -> Double {
        isPlaying ? anchorOffset + speed * date.timeIntervalSince(anchorDate) : anchorOffset
    }

    func play() {
        anchorDate = Date()
        isPlaying = true
    }

    func pause() {
        anchorOffset = offset(at: Date())
        isPlaying = false
    }

    func restart() {
        anchorOffset = 0
        anchorDate = Date()
    }

    func nudge(_ points: Double) {
        anchorOffset = max(0, offset(at: Date()) + points)
        anchorDate = Date()
    }

    func setSpeed(_ value: Double) {
        // Re-anchor so changing speed doesn't jump the text.
        anchorOffset = offset(at: Date())
        anchorDate = Date()
        speed = min(max(value, 5), 120)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            JSONStore.save(Saved(script: self.script, speed: self.speed, fontSize: self.fontSize), to: Self.fileURL)
        }
    }
}

struct PrompterTabView: View {
    let model: IslandModel
    @Environment(PrompterStore.self) private var prompter
    @State private var editing = false
    @State private var textHeight: CGFloat = 0

    var body: some View {
        @Bindable var prompter = prompter
        HStack(spacing: 10) {
            Group {
                if editing {
                    TextEditor(text: $prompter.script)
                        .font(.system(size: 12.5))
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(.white.opacity(0.9))
                } else {
                    reader
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            controls
                .frame(width: 92)
        }
        .onChange(of: prompter.isPlaying) { _, playing in
            // Keep the island open while reading, even when the pointer wanders off.
            if playing { model.hold("prompter") } else { model.release("prompter") }
        }
        .onDisappear {
            prompter.pause()
            model.release("prompter")
        }
    }

    private var reader: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !prompter.isPlaying)) { context in
                let offset = prompter.offset(at: context.date)
                Text(prompter.script)
                    .font(.system(size: prompter.fontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .frame(width: geo.size.width)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(GeometryReader { text in
                        Color.clear.onAppear { textHeight = text.size.height }
                            .onChange(of: text.size.height) { _, h in textHeight = h }
                    })
                    .offset(y: geo.size.height * 0.25 - offset)
                    .onChange(of: offset > Double(textHeight) + 20) { _, done in
                        if done, prompter.isPlaying { prompter.pause() }
                    }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .clipped()
            .mask(
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.18),
                    .init(color: .black, location: 0.8),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .contentShape(Rectangle())
            .onTapGesture { prompter.isPlaying ? prompter.pause() : prompter.play() }
        }
    }

    private var controls: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                circleButton(prompter.isPlaying ? "pause.fill" : "play.fill", prominent: true) {
                    editing = false
                    prompter.isPlaying ? prompter.pause() : prompter.play()
                }
                circleButton("backward.end.fill") { prompter.restart() }
            }
            HStack(spacing: 4) {
                smallButton("tortoise.fill") { prompter.setSpeed(prompter.speed - 5) }
                Text("\(Int(prompter.speed))")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 22)
                smallButton("hare.fill") { prompter.setSpeed(prompter.speed + 5) }
            }
            HStack(spacing: 4) {
                smallButton("textformat.size.smaller") { prompter.fontSize = max(11, prompter.fontSize - 2) }
                smallButton("textformat.size.larger") { prompter.fontSize = min(30, prompter.fontSize + 2) }
            }
            Button(editing ? "Done" : "Edit Script") {
                if !editing { prompter.pause() }
                editing.toggle()
            }
            .buttonStyle(CapsuleButtonStyle(tint: .white.opacity(0.85)))
            .font(.system(size: 10, weight: .semibold))
        }
        .frame(maxHeight: .infinity)
    }

    private func circleButton(_ symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 13 : 10, weight: .bold))
                .foregroundStyle(prominent ? .black : .white)
                .frame(width: prominent ? 32 : 26, height: prominent ? 32 : 26)
                .background(Circle().fill(prominent ? .white : .white.opacity(0.12)))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func smallButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 24, height: 20)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.1)))
        }
        .buttonStyle(PressableButtonStyle())
    }
}
