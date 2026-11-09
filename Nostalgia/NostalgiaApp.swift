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
        .defaultSize(width: 1039, height: 655)
        .commands {
            CommandMenu("Library") {
                Button("Search") { library.focusSearch() }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Sync Library") { library.sync() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(library.isUpdating)
                Divider()
                if library.isRunning {
                    Button("Stop") { library.stop() }
                } else {
                    Button("Play") { library.launchSelected() }
                        .disabled(library.selection.isEmpty)
                }
                Button("Show in Finder") { library.revealSelected() }
                    .disabled(library.selection.isEmpty)
            }
        }

        Settings {
            SettingsView(model: library)
        }
    }
}
