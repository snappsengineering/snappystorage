import SwiftUI

enum Style {

    // MARK: - Palette

    enum Palette {
        static let background = Color(light: 0xF4F4F7, dark: 0x121217)
        static let surface = Color(light: 0xFFFFFF, dark: 0x22222A)
        static let stroke = Color(light: 0xD9D9E0, dark: 0x34343E)
        static let text = Color(light: 0x111116, dark: 0xFFFFFF)
        static let secondaryText = Color(light: 0x5B5B66, dark: 0xA3A3AE)
        static let accent = Color(hex: 0x5B8CFF)
        static let warning = Color(hex: 0xFF5A4E)
        static let green = Color(hex: 0x2EA475)
        static let purple = Color(hex: 0xB36BFF)
    }

    // MARK: - Metrics

    enum Spacing {
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let section: CGFloat = 24
    }

    enum Radius {
        static let control: CGFloat = 12
        static let card: CGFloat = 24
    }

    static let maxContentWidth: CGFloat = 480
    static let minTouchTarget: CGFloat = 44
}

extension Color {

    // MARK: - Lifecycle

    init(hex: UInt32) {
        self.init(light: hex, dark: hex)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

extension View {

    // MARK: - Surfaces

    func card() -> some View {
        padding(Style.Spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(radius: Style.Radius.card)
            .shadow(color: .black.opacity(0.08), radius: 14, y: 8)
    }

    func field() -> some View {
        padding(Style.Spacing.medium)
            .frame(minHeight: Style.minTouchTarget)
            .surface(radius: Style.Radius.control)
    }

    // MARK: - Private

    private func surface(radius: CGFloat) -> some View {
        background(Style.Palette.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Style.Palette.stroke, lineWidth: 0.5)
            )
    }
}
