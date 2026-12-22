import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A sidebar with General and Advanced, for the whole library, and one pane per emulator in use. The panes
/// opened are kept in a history that the back and forward buttons before the title walk through, as in Xcode's settings.
struct SettingsView: View {
    @Bindable var model: LibraryModel
    @Bindable var updater: Updater

    enum Pane: Hashable {
        case general
        case advanced
        case emulator(Emulator)

        var title: String {
            switch self {
            case .general: "General"
            case .advanced: "Advanced"
            case .emulator(let emulator): emulator.displayName
            }
        }
    }

    /// The sidebar keeps one width. SwiftUI lets its edge be dragged past the maximum, so the split view item is held too.
    static let sidebarWidth: CGFloat = 185

    @State private var history: [Pane] = [.general]
    @State private var position = 0

    private var pane: Pane { history[position] }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { pane }, set: { open($0) })) {
                sidebarLabel("General", systemImage: "gearshape")
                    .tag(Pane.general)
                sidebarLabel("Advanced", systemImage: "wrench.and.screwdriver")
                    .tag(Pane.advanced)
                // With no emulator turned on, the section would be a heading over nothing.
                if !enabledEmulators.isEmpty {
                    Section("Emulators") {
                        ForEach(enabledEmulators) { emulator in
                            Label {
                                Text(emulator.displayName)
                            } icon: {
                                EmulatorIcon(emulator: emulator, path: model.settings.appPath(for: emulator))
                            }
                            .tag(Pane.emulator(emulator))
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: SettingsView.sidebarWidth, ideal: SettingsView.sidebarWidth,
                                            max: SettingsView.sidebarWidth)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch pane {
                case .general:
                    GeneralSettings(model: model)
                case .advanced:
                    AdvancedSettings(model: model, updater: updater)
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
                // Plain text beside the button, without the glass a toolbar item gets.
                if #available(macOS 26.0, *) {
                    ToolbarItem(placement: .primaryAction) { lastSync }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .primaryAction) { lastSync }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.sync()
                    } label: {
                        Label("Sync Library", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(model.isUpdating)
                    .help("Sync Library")
                }
            }
        }
        .frame(width: 720, height: 560)
        .background(UnifiedSettingsToolbar(title: pane.title))
        .onChange(of: enabledEmulators) { dropTurnedOffPanes() }
    }

    private func sidebarLabel(_ title: String, systemImage: String) -> some View {
        Label {
            Text(title)
        } icon: {
            SidebarSymbol(name: systemImage)
        }
    }

    private var lastSync: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text("Last Sync")
            // Counted from the present each second, so it stays right while the window is open.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(model.lastSync?.formatted(.relative(presentation: .named)) ?? "Never")
                    .monospacedDigit()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize()
        .padding(.trailing, 6)
        .accessibilityElement(children: .combine)
    }

    private var enabledEmulators: [Emulator] {
        Emulator.allCases.filter { model.settings.isEnabled($0) }
    }

    /// An emulator turned off leaves the sidebar, so its panes leave the history too.
    private func dropTurnedOffPanes() {
        var kept: [Pane] = []
        var keptPosition = 0
        for (index, entry) in history.enumerated() {
            if case .emulator(let emulator) = entry, !model.settings.isEnabled(emulator) { continue }
            if entry == kept.last { continue }
            if index <= position { keptPosition = kept.count }
            kept.append(entry)
        }
        if kept.isEmpty { kept = [.general] }
        history = kept
        position = min(keptPosition, kept.count - 1)
    }

    /// A pane chosen in the sidebar drops the forward history, as a browser does.
    private func open(_ next: Pane?) {
        guard let next, next != pane else { return }
        history = Array(history.prefix(position + 1)) + [next]
        position = history.count - 1
    }
}

/// The sidebar tints a symbol gray while the window is inactive, so the symbols of the rows not selected flashed
/// as Settings opened and became key. A color of its own keeps the symbol as it is: the accent color, and white on
/// the selected row's accent background, as its text is.
private struct SidebarSymbol: View {
    var name: String
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Image(systemName: name)
            .foregroundStyle(prominence == .increased ? Color.white : Color.accentColor)
    }
}

/// The Settings scene draws its window with the preference toolbar style: a small centered title, and the toolbar
/// items on a row under it. The unified style puts the back and forward pair and a large title on one row, as Xcode does.
/// SwiftUI sets the style again when the panes change, so it is set on every update. The sidebar's split view item
/// gets one thickness here as well, since SwiftUI leaves its edge draggable.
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
            if let contentView = window.contentView, let sidebar = Self.sidebarItem(in: contentView) {
                let width = SettingsView.sidebarWidth
                if sidebar.minimumThickness != width { sidebar.minimumThickness = width }
                if sidebar.maximumThickness != width { sidebar.maximumThickness = width }
                if sidebar.canCollapse { sidebar.canCollapse = false }
            }
        }

        /// The first split view item of the split view controller under the window's content.
        private static func sidebarItem(in view: NSView) -> NSSplitViewItem? {
            if let splitView = view as? NSSplitView,
               let controller = splitView.delegate as? NSSplitViewController,
               let item = controller.splitViewItems.first {
                return item
            }
            for subview in view.subviews {
                if let item = sidebarItem(in: subview) { return item }
            }
            return nil
        }
    }
}

/// The application's own icon, or the emulator's logo from the asset catalog for a command-line emulator.
/// Until its application or program is set and found, a gray tile with a question mark.
struct EmulatorIcon: View {
    var emulator: Emulator
    var path: String?
    var size: CGFloat = 16
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: size, height: size)
        } else {
            placeholder
        }
    }

    private var icon: NSImage? {
        guard let path, !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        if emulator.isCommandLine {
            return NSImage(named: "Emulator-\(emulator.rawValue)") ?? NSWorkspace.shared.icon(for: .unixExecutable)
        }
        return NSWorkspace.shared.icon(forFile: path)
    }

    /// On the macOS icon grid, as the logos are: the tile is about 80% of the icon, with rounded corners.
    /// The quaternary fill read well in Dark but too dark in Light, with little contrast for the mark, so Light has
    /// colors of its own: a pale tile and a darker mark.
    private var placeholder: some View {
        let isDark = colorScheme == .dark
        return RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
            .fill(isDark ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Color(white: 0.97)))
            .overlay {
                if !isDark {
                    RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5)
                }
            }
            .frame(width: size * 0.82, height: size * 0.82)
            .overlay {
                Image(systemName: "questionmark")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(isDark ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(white: 0.45)))
            }
            .frame(width: size, height: size)
    }
}

/// The emulators to turn on, the library's last sync and the sync at launch, and the appearance.
private struct GeneralSettings: View {
    var model: LibraryModel

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                          alignment: .leading, spacing: 12) {
                    ForEach(Emulator.allCases) { emulator in
                        Toggle(isOn: Binding(
                            get: { model.settings.isEnabled(emulator) },
                            set: { model.setEnabled(emulator, $0) }
                        )) {
                            Text(emulator.displayName)
                            Text(ListFormatter.localizedString(byJoining: emulator.systems.map(\.title)))
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Emulators")
            } footer: {
                Text("Turn on the emulators installed on your Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section("Library") {
                LabeledContent("Last Sync", value: model.lastSync?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Sync automatically at launch", isOn: Binding(
                        get: { model.syncsAtLaunch },
                        set: { model.setSyncsAtLaunch($0) }
                    ))
                    Text("Looks for added and removed games each time Nostalgia opens.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                AppearancePicker(selection: Binding(get: { model.appearance }, set: { model.setAppearance($0) }))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            } header: {
                Text("Appearance")
            } footer: {
                Text("Automatic follows the appearance of your Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// The first group of Advanced.
private struct UpdateSection: View {
    @Bindable var updater: Updater

    var body: some View {
        Section("Updates") {
            HStack {
                Text("Nostalgia \(updater.currentVersion)")
                Spacer(minLength: 8)
                status
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
                Text("Looks for a new version of Nostalgia once a day.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
    }

    /// A green check when this is the latest version, as an emulator's Compatible. Nothing when it is not known.
    @ViewBuilder
    private var status: some View {
        switch updater.status {
        case .unknown:
            EmptyView()
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .upToDate:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Latest Version")
            }
        case .available(let version):
            HStack(spacing: 4) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.tint)
                Text("Version \(version) Available")
            }
        }
    }
}

private struct AdvancedSettings: View {
    var model: LibraryModel
    var updater: Updater
    @State private var isConfirmingRebuild = false
    @State private var isConfirmingReset = false
    @State private var window = WeakWindow()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Form {
            UpdateSection(updater: updater)
            Section("Reset") {
                VStack(alignment: .leading, spacing: 6) {
                    Button("Restore Default View") {
                        model.resetView()
                    }
                    Text("Puts the window and the list back as they were at first.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    // The destructive role does not reliably tint a push button in a form, so the label is red too.
                    Button(role: .destructive) {
                        isConfirmingRebuild = true
                    } label: {
                        Text("Rebuild Library…")
                            .foregroundStyle(.red)
                    }
                    .disabled(model.isUpdating)
                    Text("Builds the library again from scratch. Your edits are lost.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Button(role: .destructive) {
                        isConfirmingReset = true
                    } label: {
                        Text("Reset Nostalgia…")
                            .foregroundStyle(.red)
                    }
                    .disabled(model.isRunning)
                    Text("Deletes the library and every setting, and starts setup again. Your edits are lost.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Help") {
                VStack(alignment: .leading, spacing: 6) {
                    Link("Report a Problem…", destination: URL(string: "https://github.com/michelegiorgi/nostalgia/issues")!)
                    Text("If something doesn't work, open an issue on Nostalgia's GitHub repository.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task { updater.probeForUpdates() }
        .background(WindowReader(window: window))
        .confirmationDialog("Reset Nostalgia?", isPresented: $isConfirmingReset) {
            Button("Reset Nostalgia", role: .destructive) {
                reset()
            }
        } message: {
            Text("The library, your edits, and every setting will be deleted, and setup will start as on a first launch.")
        }
        .confirmationDialog("Rebuild the library?", isPresented: $isConfirmingRebuild) {
            Button("Rebuild Library", role: .destructive) {
                model.rebuild()
            }
        } message: {
            Text("Your edits to titles, details, and covers will be lost.")
        }
    }
}

extension AdvancedSettings {
    /// Setup is due before the main window closes, so closing it doesn't quit Nostalgia. Closing the windows writes
    /// their place to the defaults, so they are cleared again once the windows are gone, before setup opens.
    private func reset() {
        model.resetEverything()
        dismissWindow(id: "main")
        window.window?.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [model, openWindow] in
            model.clearDefaults()
            openWindow(id: "setup")
        }
    }
}

/// The Settings window, kept so Reset Nostalgia can close it.
private final class WeakWindow {
    weak var window: NSWindow?
}

private struct WindowReader: NSViewRepresentable {
    var window: WeakWindow

    final class Reader: NSView {
        var target: WeakWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { target?.window = window }
        }
    }

    func makeNSView(context: Context) -> Reader {
        let reader = Reader()
        reader.target = window
        return reader
    }

    func updateNSView(_ view: Reader, context: Context) {
        view.target = window
        if let current = view.window { window.window = current }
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
    @State private var version: EmulatorVersion?
    @State private var isReadingVersion = true

    private static let appType = UTType("com.apple.application-bundle") ?? .application

    var body: some View {
        Form {
            Section("Main") {
                appRow
                versionRow
            }
            Section("Folders") {
                ForEach(emulator.systems) { system in
                    folderBlock(system)
                }
            }
            // An emulator that keeps no game folder has no default to restore.
            if emulator.keepsGameFolders {
                Section("Reset") {
                    VStack(alignment: .leading, spacing: 6) {
                        Button("Restore Default Folders") {
                            model.restoreDefaultFolders(for: emulator)
                        }
                        .disabled(model.isUpdating)
                        Text("Replaces every folder above with the ROM folders set in \(emulator.displayName).")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task(id: model.settings.appPath(for: emulator)) {
            isReadingVersion = true
            version = await EmulatorVersion.read(emulator, at: model.settings.appPath(for: emulator))
            isReadingVersion = false
        }
        // One importer for every choice. Two importers on the same view do not both present reliably.
        .fileImporter(isPresented: $isPicking, allowedContentTypes: allowedTypes) { result in
            guard let target = pickTarget, case .success(let url) = result else { return }
            pickTarget = nil
            switch target {
            case .app:
                model.setAppPath(emulator, path: url.path)
            case .folder(let system):
                model.addFolder(system: system, emulator: emulator, path: url.path)
            }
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
        HStack {
            rowLabel(emulator.isCommandLine ? "Program" : "Application")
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

    /// The installed version under the path, and on the trailing edge whether it matches the one Nostalgia was set up with.
    private var versionRow: some View {
        HStack {
            rowLabel("Version")
            if let version {
                Text(version.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                versionStatus(version)
            } else {
                if !isReadingVersion {
                    Text("Unknown")
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
        }
    }

    /// Green when the version matches; yellow, never red, when it is newer or older, since it may still work.
    private func versionStatus(_ version: EmulatorVersion) -> some View {
        let tested = emulator.testedVersion
        let (title, symbol, color): (String, String, Color) = switch EmulatorVersion(tested).map(version.match) ?? .same {
        case .same: ("Compatible", "checkmark.circle.fill", .green)
        case .newer: ("Newer Version", "arrow.up.circle.fill", .yellow)
        case .older: ("Outdated Version", "arrow.down.circle.fill", .yellow)
        }
        return HStack(spacing: 4) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(title)
        }
        .help("Nostalgia is set up for \(emulator.displayName) \(tested).")
    }

    /// One width for the labels of Main, so the path and the version start at the same place.
    private func rowLabel(_ title: String) -> some View {
        Text(title)
            .frame(width: 90, alignment: .leading)
    }

    private func folderBlock(_ system: GameSystem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(system.title)
                .font(.headline)
            let folders = model.folders(for: system, emulator: emulator)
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
