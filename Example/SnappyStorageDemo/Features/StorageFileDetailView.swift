import SwiftUI

struct StorageFileDetailView: View {

    // MARK: - Properties

    let file: StorageFile

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Style.Spacing.small) {
                Text("\(file.sizeText) · \(file.modified.formatted(date: .abbreviated, time: .standard))")
                    .font(.subheadline)
                    .foregroundStyle(Style.Palette.secondaryText)
                Divider()
                Text(file.contents)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Style.Palette.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .card()
            .padding(Style.Spacing.large)
            .frame(maxWidth: Style.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Style.Palette.background.ignoresSafeArea())
        .navigationTitle(file.fileName)
        .navigationBarTitleDisplayMode(.inline)
    }
}
