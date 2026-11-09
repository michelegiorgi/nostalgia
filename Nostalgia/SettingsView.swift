import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A sidebar with General, for the whole library, and one pane per emulator. The panes opened are kept in a history
/// that the back and forward buttons before the title walk through, as in Xcode's settings.
struct SettingsView: View {
    @Bindable var model: LibraryModel

    enum Pane: Hashable {
        case general
        case emulator(Emulator)

        var title: String {
            switch self {
            case .general: "General"
            case .emulator(let emulator): emulator.displayName
            }
        }
    }

    @State private var history: [Pane] = [.general]
    @State private var position = 0

    private var pane: Pane { history[position] }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { pane }, set: { open($0) })) {
                Label("General", systemImage: "gearshape")
                    .tag(Pane.general)
                Section("Emulators") {
                    ForEach(Emulator.allCases) { emulator in
                        Label {
                            Text(emulator.displayName)
                        } icon: {
                            EmulatorIcon(emulator: emulator, path: model.settings.appPath(for: emulator))
                        }
                        .tag(Pane.emulator(emulator))
                    }
                }
            }
            .navigationSplitViewColumnWidth(190)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch pane {
                case .general:
                    GeneralSettings(model: model)
                case .emulator(let emulator):
                    EmulatorSettings(model: model, emulator: emulator)
                        .id(emulator)
                }
            }
            .navigationTitle(pane.title)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    ControlGroup {
                        Button {
                            position -= 1
                        } label: {
                            Label("Back", systemImage: "chevron.left")
                        }
                        .disabled(position == 0)
                        .help("Back")
                        Button {
                            position += 1
                        } label: {
                            Label("Forward", systemImage: "chevron.right")
                        }
                        .disabled(position == history.count - 1)
                        .help("Forward")
                    }
                    .controlGroupStyle(.navigation)
                }
            }
        }
        .frame(width: 720, height: 560)
        .background(UnifiedSettingsToolbar(title: pane.title))
    }

    /// A pane chosen in the sidebar drops the forward history, as a browser does.
    private func open(_ next: Pane?) {
        guard let next, next != pane else { return }
        history = Array(history.prefix(position + 1)) + [next]
        position = history.count - 1
    }
}

/// The Settings scene draws its window with the preference toolbar style: a small centered title, and the toolbar
/// items on a row under it. The unified style puts the back and forward pair and a large title on one row, as Xcode does.
/// SwiftUI sets the style again when the panes change, so it is set on every update.
private struct UnifiedSettingsToolbar: NSViewRepresentable {
    var title: String

    func makeNSView(context: Context) -> WindowStyler { WindowStyler() }

    func updateNSView(_ view: WindowStyler, context: Context) {
        view.apply()
        DispatchQueue.main.async { view.apply() }
    }

    final class WindowStyler: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            if window.toolbarStyle != .unified { window.toolbarStyle = .unified }
            if window.titleVisibility != .visible { window.titleVisibility = .visible }
        }
    }
}

/// The application's own icon, or a terminal for a command-line emulator and one that isn't found.
private struct EmulatorIcon: View {
    var emulator: Emulator
    var path: String?

    var body: some View {
        if !emulator.isCommandLine, let path, !path.isEmpty, FileManager.default.fileExists(atPath: path) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: "terminal")
        }
    }
}

private struct GeneralSettings: View {
    var model: LibraryModel
    @State private var isConfirmingRebuild = false

    var body: some View {
        Form {
            Section("Library") {
                VStack(alignment: .leading, spacing: 6) {
                    Button("Sync Library") {
                        model.sync()
                    }
                    Text("Adds the games put in the folders since the last sync and looks up their details and covers. Removes the games whose file was deleted, renamed, or moved out of the folders. The other games keep their details and your edits.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Button("Rebuild Library…") {
                        isConfirmingRebuild = true
                    }
                    Text("Scans the folders again and looks up the details and cover of every game from the start. Your edits are lost.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(model.isUpdating)
            Section("Window") {
                VStack(alignment: .leading, spacing: 6) {
                    Button("Restore Default View") {
                        model.resetView()
                    }
                    Text("Shows the list again, puts the window back to its first size, and returns the list to its first columns, order, widths, and sorting.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Rebuild the library?", isPresented: $isConfirmingRebuild) {
            Button("Rebuild Library", role: .destructive) {
                model.rebuild()
            }
        } message: {
            Text("Every title, detail, and cover you edited goes back to what the sources have.")
        }
    }
}

private struct EmulatorSettings: View {
    var model: LibraryModel
    var emulator: Emulator

    /// What the open panel is choosing. It outlives the panel: SwiftUI sets `isPicking` to false
    /// before it calls the completion, so a target cleared by that binding would already be gone.
    private enum PickTarget {
        case app
        case folder(GameSystem)
    }

    @State private var pickTarget: PickTarget?
    @State private var isPicking = false

    private static let appType = UTType("com.apple.application-bundle") ?? .application

    var body: some View {
        Form {
            Section("Main") {
                Toggle("Use \(emulator.displayName)", isOn: Binding(
                    get: { model.settings.isEnabled(emulator) },
                    set: { model.setEnabled(emulator, $0) }
                ))
                .toggleStyle(.checkbox)
                Text(enabledText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                appRow
            }
            Section("Folders") {
                ForEach(emulator.systems) { system in
                    folderBlock(system)
                }
            }
            Section("Reset") {
                VStack(alignment: .leading, spacing: 6) {
                    Button("Reread Folders") {
                        model.rereadFolders(for: emulator)
                    }
                    .disabled(model.isUpdating)
                    Text(rereadText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        // One importer for every choice. Two importers on the same view do not both present reliably.
        .fileImporter(isPresented: $isPicking, allowedContentTypes: allowedTypes) { result in
            guard let target = pickTarget, case .success(let url) = result else { return }
            pickTarget = nil
            switch target {
            case .app:
                model.setAppPath(emulator, path: url.path)
            case .folder(let system):
                model.addFolder(system: system, path: url.path)
            }
        }
    }

    private var enabledText: String {
        let systems = ListFormatter.localizedString(byJoining: emulator.systems.map(\.title))
        return "When off, the \(systems) games are hidden and leave the system filter. The library keeps them with your edits."
    }

    /// Where Reread Folders reads from. Mupen64Plus and Mesen keep no game folder, so theirs are OpenEmu's.
    private var rereadText: String {
        let systems = ListFormatter.localizedString(byJoining: emulator.systems.map(\.title))
        switch emulator {
        case .mupen64plus, .mesen:
            return "Replaces these folders with OpenEmu's \(systems) folders, since \(emulator.displayName) keeps none, then syncs the library."
        default:
            return "Replaces these folders with the ones in \(emulator.displayName)'s settings, then syncs the library."
        }
    }

    private var allowedTypes: [UTType] {
        switch pickTarget {
        case .app: emulator.isCommandLine ? [.unixExecutable] : [Self.appType]
        case .folder, nil: [.folder]
        }
    }

    private func pick(_ target: PickTarget) {
        pickTarget = target
        isPicking = true
    }

    private var appRow: some View {
        LabeledContent(emulator.isCommandLine ? "Program" : "Application") {
            HStack {
                if let path = model.settings.appPath(for: emulator), !path.isEmpty {
                    Text(path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not found")
                        .foregroundStyle(.red)
                }
                Spacer(minLength: 8)
                Button("Choose…") { pick(.app) }
                Button("Default") { model.restoreDefaultApp(emulator) }
            }
        }
    }

    private func folderBlock(_ system: GameSystem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(system.title)
                .font(.headline)
            let folders = model.folders(for: system)
            if folders.isEmpty {
                Text("No folder")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(folders) { folder in
                    HStack {
                        Text(folder.path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button {
                            model.removeFolder(folder)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                }
            }
            Button("Add Folder…") { pick(.folder(system)) }
        }
        .padding(.vertical, 4)
    }
}
