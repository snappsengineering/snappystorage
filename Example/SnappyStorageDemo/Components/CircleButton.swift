import SwiftUI

struct CircleButton: View {

    // MARK: - Properties

    let symbol: String
    let label: String
    let tint: Color
    let action: () -> Void

    // MARK: - Body

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: Style.minTouchTarget, height: Style.minTouchTarget)
                .background(tint, in: Circle())
        }
        .accessibilityLabel(label)
    }
}
