import SwiftUI
import SnappyStorage

struct SettingsView: View {

    // MARK: - Properties

    private let preferencesService = SingleValueService<UserPreferences>(fileName: "UserPreferences")
    private let toggleService = SingleValueService<Bool>(fileName: "SingleValue")

    @AppStorage("snappystorage.demo.userDefaultsToggle") private var userDefaultsOn = false
    @State private var preferences = UserPreferences()
    @State private var singleValueOn = false
    @State private var isApplyingLoad = false
    @FocusState private var isNameFocused: Bool

    // MARK: - Body

    var body: some View {
        ScreenView(
            title: "Settings",
            subtitle: "UserDefaults and SingleValueService",
            symbol: "gearshape.fill",
            tint: Style.Palette.green
        ) {
            VStack(alignment: .leading, spacing: Style.Spacing.medium) {
                TextField("Display name", text: $preferences.displayName)
                    .field()
                    .focused($isNameFocused)
                    .submitLabel(.done)
                    .onSubmit { isNameFocused = false }
                Toggle("Persist in UserDefaults", isOn: $userDefaultsOn)
                Toggle("Persist with SingleValueService", isOn: $singleValueOn)
            }
            .card()
        }
        .onAppear(perform: load)
        .onChange(of: preferences) { _, _ in savePreferences() }
        .onChange(of: singleValueOn) { _, isOn in
            guard !isApplyingLoad else {
                isApplyingLoad = false
                return
            }
            try? toggleService.save(isOn)
        }
    }

    // MARK: - Private

    private func load() {
        preferences = (try? preferencesService.load()) ?? UserPreferences()
        let saved = (try? toggleService.load()) ?? false
        guard saved != singleValueOn else { return }
        isApplyingLoad = true
        singleValueOn = saved
    }

    private func savePreferences() {
        try? preferencesService.save(preferences)
    }
}
