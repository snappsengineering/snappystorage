import SwiftUI

struct StorageViewerView: View {

    // MARK: - Properties

    @State private var files: [StorageFile] = []

    // MARK: - Body

    var body: some View {
        ScreenView(
            title: "Storage",
            subtitle: "The JSON files saved in Application Support",
            symbol: "externaldrive.fill",
            tint: Style.Palette.purple,
            trailing: { CircleButton(symbol: "arrow.clockwise", label: "Refresh", tint: Style.Palette.purple, action: reload) },
            content: {
                if files.isEmpty {
                    EmptyStateView(
                        symbol: "tray",
                        title: "No files yet",
                        message: "Add a note or change a setting, then come back to see its file.",
                        tint: Style.Palette.purple
                    )
                } else {
                    ForEach(files) { file in
                        NavigationLink {
                            StorageFileDetailView(file: file)
                        } label: {
                            row(for: file)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        )
        .onAppear(perform: reload)
    }

    // MARK: - Private

    private func row(for file: StorageFile) -> some View {
        HStack(spacing: Style.Spacing.medium) {
            Image(systemName: "doc.text.fill")
                .foregroundStyle(Style.Palette.purple)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.fileName)
                    .font(.headline)
                    .foregroundStyle(Style.Palette.text)
                Text("\(file.sizeText) · \(file.modified.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(Style.Palette.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Style.Palette.secondaryText)
        }
        .card()
    }

    private func reload() {
        files = StorageFile.loadAll()
    }
}
