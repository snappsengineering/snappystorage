import SwiftUI

struct EmptyStateView: View {

    // MARK: - Properties

    let symbol: String
    let title: String
    let message: String
    let tint: Color

    // MARK: - Body

    var body: some View {
        VStack(spacing: Style.Spacing.small) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(tint)
            Text(title)
                .font(.headline)
                .foregroundStyle(Style.Palette.text)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Style.Palette.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(Style.Spacing.section)
        .background(
            RoundedRectangle(cornerRadius: Style.Radius.card, style: .continuous)
                .strokeBorder(Style.Palette.stroke, style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
        )
    }
}
