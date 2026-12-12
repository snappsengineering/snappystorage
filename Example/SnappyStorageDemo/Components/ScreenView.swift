import SwiftUI

struct ScreenView<Trailing: View, Content: View>: View {

    // MARK: - Properties

    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Style.Spacing.section) {
                    header
                    VStack(spacing: Style.Spacing.large) {
                        content
                    }
                }
                .padding(Style.Spacing.large)
                .frame(maxWidth: Style.maxContentWidth)
                .frame(maxWidth: .infinity)
            }
            .background(Style.Palette.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Private

    private var header: some View {
        HStack(spacing: Style.Spacing.medium) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(tint, in: RoundedRectangle(cornerRadius: Style.Radius.control, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title.bold())
                    .foregroundStyle(Style.Palette.text)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Style.Palette.secondaryText)
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

extension ScreenView where Trailing == EmptyView {

    // MARK: - Lifecycle

    init(title: String, subtitle: String, symbol: String, tint: Color, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, symbol: symbol, tint: tint, trailing: { EmptyView() }, content: content)
    }
}
