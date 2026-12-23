import SwiftUI

@main
struct NostalgiaApp: App {
    @State private var library = LibraryModel()
    @State private var updater = Updater()

    var body: some Scene {
        // One window: Window, unlike WindowGroup, offers no New Window, and closing it quits Nostalgia.
        Window("Nostalgia", id: "main") {
            MainWindow(library: library)
        }
        .defaultSize(width: 1039, height: 655)
        .defaultLaunchBehavior(library.needsSetup ? .suppressed : .presented)
        .commands {
            CommandGroup(replacing: .newItem) {}
            // The standard panel adds the build in parentheses after the version. An empty build leaves it out.
            CommandGroup(replacing: .appInfo) {
                Button("About Nostalgia") {
                    NSApp.orderFrontStandardAboutPanel(options: [.version: ""])
                }
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
            CommandGroup(before: .toolbar) {
                LayoutCommands(library: library)
                Divider()
                Button("Switch Between Light and Dark") { library.switchAppearance() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(library.needsSetup)
                Divider()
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

        // The first launch opens this window in place of the main one; see docs/adr/0013-setup.md.
        Window("Welcome to Nostalgia", id: "setup") {
            SetupWindow(library: library)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .defaultLaunchBehavior(library.needsSetup ? .presented : .suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Settings {
            SettingsView(model: library, updater: updater)
        }
    }
}

/// The layouts in the View menu, in the order of the layout switch, with a check on the one shown.
private struct LayoutCommands: View {
    var library: LibraryModel
    @AppStorage("nostalgia.layout") private var layout = LibraryLayout.list

    var body: some View {
        item("List", .list, "1")
        item("Grid", .grid, "2")
        item("Box Flow", .boxFlow, "3")
    }

    private func item(_ title: String, _ value: LibraryLayout, _ key: KeyEquivalent) -> some View {
        Toggle(title, isOn: Binding(get: { layout == value }, set: { _ in library.showLayout(value) }))
            .keyboardShortcut(key, modifiers: .command)
            .disabled(library.needsSetup)
    }
}

/// The main window. One left open by an earlier run comes back at launch whatever the launch behavior says,
/// so while setup is due it gives way to the setup window.
private struct MainWindow: View {
    var library: LibraryModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        NavigationStack {
            ContentView(model: library)
        }
        .background(QuitOnClose { !library.needsSetup })
        .onAppear {
            guard library.needsSetup else { return }
            openWindow(id: "setup")
            dismissWindow(id: "main")
        }
        .task {
            // The saved library is shown, with its selection in view, before the scan starts.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            library.syncAtLaunch()
        }
    }
}

/// The setup window. It closes by itself if it comes back once setup is over.
private struct SetupWindow: View {
    var library: LibraryModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        // A new identity after each reset starts setup from the welcome, with what this Mac has now.
        SetupView(model: library)
            .id(library.setupRuns)
            .background(QuitOnClose { library.needsSetup })
            .onAppear {
                if !library.needsSetup { dismissWindow(id: "setup") }
            }
    }
}

/// Quits Nostalgia when its window closes, even while Settings is open. The setup window quits only while setup
/// is not over: finishing or skipping it closes it too. `isActive` is asked as the window closes, since a view update
/// would come after it.
private struct QuitOnClose: NSViewRepresentable {
    var isActive: @MainActor () -> Bool

    final class Watcher: NSView {
        var isActive: @MainActor () -> Bool = { true }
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
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.isActive() ?? true { NSApp.terminate(nil) }
                }
            }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.isActive = isActive }
}
