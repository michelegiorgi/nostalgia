import SwiftUI

@main
struct NostalgiaApp: App {
    @State private var library = LibraryModel()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentView(model: library)
            }
        }
        .defaultSize(width: 1180, height: 680)
        .commands {
            CommandMenu("Library") {
                Button("Search") { library.focusSearch() }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Rescan") { library.reload() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button("Play") { library.launchSelected() }
                    .disabled(library.selection.isEmpty)
                Button("Show in Finder") { library.revealSelected() }
                    .disabled(library.selection.isEmpty)
            }
        }

        Settings {
            SettingsView(model: library)
        }
    }
}
