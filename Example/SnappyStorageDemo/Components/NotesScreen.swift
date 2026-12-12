import SwiftUI

struct NotesScreen: View {

    // MARK: - Properties

    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let notes: [Note]
    let onSave: (Note) -> Void
    let onDelete: (Note) -> Void

    @State private var draft: Note?

    // MARK: - Body

    var body: some View {
        ScreenView(
            title: title,
            subtitle: subtitle,
            symbol: symbol,
            tint: tint,
            trailing: { CircleButton(symbol: "plus", label: "Add note", tint: tint, action: addNote) },
            content: {
                if notes.isEmpty {
                    Button(action: addNote) {
                        EmptyStateView(
                            symbol: "note.text",
                            title: "No notes yet",
                            message: "Tap here or + to add your first note.",
                            tint: tint
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(notes.sorted { $0.createdAt > $1.createdAt }) { note in
                        row(for: note)
                    }
                }
            }
        )
        .fullScreenCover(item: $draft) { note in
            NoteEditor(note: note, onSave: onSave)
        }
    }

    // MARK: - Private

    private func row(for note: Note) -> some View {
        HStack(spacing: Style.Spacing.medium) {
            Button { draft = note } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.title)
                        .font(.headline)
                        .foregroundStyle(Style.Palette.text)
                    if !note.body.isEmpty {
                        Text(note.body)
                            .font(.subheadline)
                            .foregroundStyle(Style.Palette.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button { onDelete(note) } label: {
                Image(systemName: "trash")
                    .foregroundStyle(Style.Palette.warning)
                    .frame(width: Style.minTouchTarget, height: Style.minTouchTarget)
            }
            .accessibilityLabel("Delete note")
        }
        .card()
    }

    private func addNote() {
        draft = Note(title: "")
    }
}
