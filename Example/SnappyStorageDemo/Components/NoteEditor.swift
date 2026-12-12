import SwiftUI

struct NoteEditor: View {

    // MARK: - Properties

    let note: Note
    let onSave: (Note) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var text: String
    @FocusState private var focus: Field?

    private enum Field {
        case title
        case body
    }

    // MARK: - Lifecycle

    init(note: Note, onSave: @escaping (Note) -> Void) {
        self.note = note
        self.onSave = onSave
        _title = State(initialValue: note.title)
        _text = State(initialValue: note.body)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: Style.Spacing.medium) {
                TextField("Title", text: $title)
                    .field()
                    .focused($focus, equals: .title)
                    .submitLabel(.next)
                    .onSubmit { focus = .body }
                TextField("Body", text: $text)
                    .field()
                    .focused($focus, equals: .body)
                    .submitLabel(.done)
                    .onSubmit { focus = nil }
                Spacer()
            }
            .padding(Style.Spacing.large)
            .background(Style.Palette.background.ignoresSafeArea())
            .navigationTitle(note.title.isEmpty ? "New Note" : "Edit Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(title.isEmpty)
                }
            }
        }
        .onAppear { focus = .title }
    }

    // MARK: - Private

    private func save() {
        var updated = note
        updated.title = title
        updated.body = text
        onSave(updated)
        dismiss()
    }
}
