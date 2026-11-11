import SwiftUI

@main
struct NostalgiaApp: App {
    @State private var library = LibraryModel()

    var body: some Scene {
        // One window: Window, unlike WindowGroup, offers no New Window, and closing it quits Nostalgia.
        Window("Nostalgia", id: "main") {
            NavigationStack {
                ContentView(model: library)
            }
            .background(QuitOnClose())
        }
        .defaultSize(width: 1039, height: 655)
        .commands {
            CommandGroup(replacing: .newItem) {}
            // The standard panel adds the build in parentheses after the version. An empty build leaves it out.
            CommandGroup(replacing: .appInfo) {
                Button("About Nostalgia") {
                    NSApp.orderFrontStandardAboutPanel(options: [.version: ""])
                }
            }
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

/// Quits Nostalgia when its window closes, even while Settings is open.
private struct QuitOnClose: NSViewRepresentable {
    final class Watcher: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) {}
}
