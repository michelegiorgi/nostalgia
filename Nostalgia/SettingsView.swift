import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var model: LibraryModel
    /// What the open panel is choosing. It outlives the panel: SwiftUI sets `isPicking` to false
    /// before it calls the completion, so a target cleared by that binding would already be gone.
    private enum PickTarget {
        case app(Emulator)
        case folder(GameSystem)
    }

    @State private var pickTarget: PickTarget?
    @State private var isPicking = false

    private static let appType = UTType("com.apple.application-bundle") ?? .application

    var body: some View {
        Form {
            ForEach(Emulator.allCases) { emulator in
                Section(emulator.displayName) {
                    appRow(emulator)
                    ForEach(emulator.systems) { system in
                        folderBlock(system)
                    }
                }
            }
            Section {
                Button("Reread from the emulators") {
                    model.reimport()
                }
                Text("Replaces the folders with the ones read from the configuration files. An application you chose yourself stays where you put it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 640, height: 620)
        // One importer for every choice. Two importers on the same view do not both present reliably.
        .fileImporter(isPresented: $isPicking, allowedContentTypes: allowedTypes) { result in
            guard let target = pickTarget, case .success(let url) = result else { return }
            pickTarget = nil
            switch target {
            case .app(let emulator):
                model.setAppPath(emulator, path: url.path)
            case .folder(let system):
                model.addFolder(system: system, path: url.path)
            }
        }
    }

    private var allowedTypes: [UTType] {
        switch pickTarget {
        case .app(let emulator): emulator.isCommandLine ? [.unixExecutable] : [Self.appType]
        case .folder, nil: [.folder]
        }
    }

    private func pick(_ target: PickTarget) {
        pickTarget = target
        isPicking = true
    }

    private func appRow(_ emulator: Emulator) -> some View {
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
                Button("Choose…") { pick(.app(emulator)) }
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
