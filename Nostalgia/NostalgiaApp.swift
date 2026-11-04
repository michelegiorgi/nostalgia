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
            CommandMenu("Libreria") {
                Button("Cerca") { library.focusSearch() }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Riscansiona") { library.reload() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button("Gioca") { library.launchSelected() }
                    .disabled(library.selection.isEmpty)
                Button("Mostra nel Finder") { library.revealSelected() }
                    .disabled(library.selection.isEmpty)
            }
        }

        Settings {
            SettingsView(model: library)
        }
    }
}
