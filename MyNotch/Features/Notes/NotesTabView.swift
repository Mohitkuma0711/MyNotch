import SwiftUI

struct QuickNote: Codable, Identifiable, Equatable {
    let id: UUID
    var text: String
    var modified: Date

    var title: String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? "New Note" : first
    }
}

/// Quick notes kept in Application Support (notes.json). Saves shortly after typing stops.
@MainActor
@Observable
final class NotesStore {
    private(set) var notes: [QuickNote] = []
    var selectedID: UUID?

    @ObservationIgnored private static let fileURL = AppPaths.file("notes.json")
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init() {
        notes = JSONStore.load([QuickNote].self, from: Self.fileURL) ?? []
        if notes.isEmpty { notes = [QuickNote(id: UUID(), text: "", modified: Date())] }
        selectedID = notes.first?.id
    }

    var selected: QuickNote? { notes.first { $0.id == selectedID } }

    func text(for id: UUID) -> String {
        notes.first { $0.id == id }?.text ?? ""
    }

    func setText(_ text: String, for id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].text != text else { return }
        notes[index].text = text
        notes[index].modified = Date()
        scheduleSave()
    }

    func add() {
        // Reuse an empty note instead of piling up blanks.
        if let empty = notes.first(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            selectedID = empty.id
            return
        }
        let note = QuickNote(id: UUID(), text: "", modified: Date())
        notes.insert(note, at: 0)
        selectedID = note.id
        scheduleSave()
    }

    func delete(_ id: UUID) {
        notes.removeAll { $0.id == id }
        if notes.isEmpty { notes = [QuickNote(id: UUID(), text: "", modified: Date())] }
        if selectedID == id || selected == nil { selectedID = notes.first?.id }
        saveNow()
    }

    func copy(_ id: UUID) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text(for: id), forType: .string)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        JSONStore.save(notes, to: Self.fileURL)
    }
}

struct NotesTabView: View {
    @Environment(NotesStore.self) private var store

    var body: some View {
        HStack(spacing: 10) {
            list
                .frame(width: 150)
            Divider().overlay(Color.white.opacity(0.08))
            editor
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onDisappear { store.saveNow() }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Notes")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { store.add() }
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help("New note")
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(store.notes) { note in
                        row(note)
                    }
                }
            }
        }
    }

    private func row(_ note: QuickNote) -> some View {
        let selected = note.id == store.selectedID
        return Button {
            store.selectedID = note.id
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(note.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(selected ? 0.95 : 0.7))
                    .lineLimit(1)
                Text(note.modified.formatted(.relative(presentation: .named)))
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(selected ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Copy Text") { store.copy(note.id) }
            Button("Delete Note", role: .destructive) { withAnimation { store.delete(note.id) } }
        }
    }

    @ViewBuilder private var editor: some View {
        if let id = store.selectedID {
            ZStack(alignment: .topLeading) {
                TextEditor(text: Binding(get: { store.text(for: id) }, set: { store.setText($0, for: id) }))
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .foregroundStyle(.white.opacity(0.9))
                if store.text(for: id).isEmpty {
                    Text("Type a note… (click here first)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.3))
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .id(id)
        }
    }
}
