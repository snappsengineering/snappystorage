import SwiftUI

struct ContentView: View {

    // MARK: - Body

    var body: some View {
        TabView {
            NotesView()
                .tabItem { Label("Notes", systemImage: "note.text") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
            StorageViewerView()
                .tabItem { Label("Storage", systemImage: "externaldrive.fill") }
        }
        .tint(Style.Palette.accent)
    }
}
