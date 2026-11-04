import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var model: LibraryModel
    @State private var pickingApp: Emulator?
    @State private var pickingFolder: GameSystem?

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
        .fileImporter(
            isPresented: Binding(
                get: { pickingApp != nil },
                set: { if !$0 { pickingApp = nil } }
            ),
            allowedContentTypes: [Self.appType]
        ) { result in
            guard let emulator = pickingApp, case .success(let url) = result else { return }
            model.setAppPath(emulator, path: url.path)
        }
        .fileImporter(
            isPresented: Binding(
                get: { pickingFolder != nil },
                set: { if !$0 { pickingFolder = nil } }
            ),
            allowedContentTypes: [.folder]
        ) { result in
            guard let system = pickingFolder, case .success(let url) = result else { return }
            model.addFolder(system: system, path: url.path)
        }
    }

    private func appRow(_ emulator: Emulator) -> some View {
        LabeledContent("Application") {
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
                Button("Choose…") { pickingApp = emulator }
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
            Button("Add Folder…") { pickingFolder = system }
        }
        .padding(.vertical, 4)
    }
}
