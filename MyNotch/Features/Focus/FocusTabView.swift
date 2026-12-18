import SwiftUI

struct FocusTabView: View {
    @Environment(FocusService.self) private var focus

    var body: some View {
        HStack(spacing: 14) {
            PomodoroPanel()
                .frame(width: 210)
            Divider().overlay(Color.white.opacity(0.08))
            TodoListView()
                .frame(maxWidth: .infinity)
        }
    }
}

struct PomodoroPanel: View {
    @Environment(FocusService.self) private var focus

    var body: some View {
        HStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.1), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: focus.progress(at: context.date))
                        .stroke(focus.phase.tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: focus.progress(at: context.date))
                    Text(CountdownFormat.string(focus.remaining(at: context.date)))
                        .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(countsDown: true))
                }
            }
            .frame(width: 92, height: 92)

            VStack(alignment: .leading, spacing: 8) {
                Label(focus.phase.title, systemImage: focus.phase.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(focus.phase.tint)
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { index in
                        Circle()
                            .fill(index < focus.completedToday % 4 || (focus.completedToday > 0 && focus.completedToday % 4 == 0) ? focus.phase.tint : .white.opacity(0.15))
                            .frame(width: 6, height: 6)
                    }
                    Text("\(focus.completedToday) today")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.leading, 2)
                }
                HStack(spacing: 8) {
                    roundButton(focus.isRunning ? "pause.fill" : "play.fill", prominent: true) { focus.startOrPause() }
                    roundButton("arrow.counterclockwise") { focus.reset() }
                        .disabled(!focus.isActive)
                    roundButton("forward.end.fill") { focus.skip() }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func roundButton(_ symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 13 : 11, weight: .bold))
                .foregroundStyle(prominent ? .black : .white)
                .frame(width: prominent ? 32 : 26, height: prominent ? 32 : 26)
                .background(Circle().fill(prominent ? focus.phase.tint : .white.opacity(0.12)))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct TodoListView: View {
    @Environment(FocusService.self) private var focus
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(.white.opacity(0.5))
                TextField("Add a to-do and press Return", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($fieldFocused)
                    .onSubmit {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { focus.addTodo(draft) }
                        draft = ""
                    }
                if focus.todos.contains(where: \.done) {
                    Button("Clear done") { withAnimation { focus.clearCompleted() } }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.07)))

            if focus.todos.isEmpty {
                Text("No to-dos. Enjoy the calm.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(focus.todos) { item in
                            TodoRow(item: item)
                        }
                    }
                }
            }
        }
    }
}

struct TodoRow: View {
    let item: TodoItem
    @Environment(FocusService.self) private var focus
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { focus.toggle(item) }
            } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(item.done ? .green : .white.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            Text(item.title)
                .font(.system(size: 12))
                .strikethrough(item.done, color: .white.opacity(0.4))
                .foregroundStyle(item.done ? .white.opacity(0.4) : .white.opacity(0.9))
                .lineLimit(1)
            Spacer(minLength: 4)
            if hovering {
                Button {
                    withAnimation { focus.delete(item) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(hovering ? 0.06 : 0)))
        .onHover { hovering = $0 }
    }
}
