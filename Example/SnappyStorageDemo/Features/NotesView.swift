import SwiftUI
import SnappyStorage

struct NotesView: View {

    // MARK: - Properties

    private let service = Service<Note>()

    @State private var notes: [Note] = []

    // MARK: - Body

    var body: some View {
        NotesScreen(
            title: "Notes",
            subtitle: "Service<Note> saves to Note.json",
            symbol: "note.text",
            tint: Style.Palette.accent,
            notes: notes,
            onSave: { note in
                service.save(note)
                reload()
            },
            onDelete: { note in
                service.delete(note)
                reload()
            }
        )
        .animation(.default, value: notes.map(\.id))
        .onAppear(perform: reload)
    }

    // MARK: - Private

    private func reload() {
        notes = Array(service.fetchAll())
    }
}
