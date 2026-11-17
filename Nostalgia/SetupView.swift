import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The window of a first launch: a welcome, the choice of emulators, one step per chosen emulator, the appearance,
/// and an end.
/// Everything sits in the middle of the window but Skip, which ends setup with the emulators whose step was passed.
struct SetupView: View {
    var model: LibraryModel

    private enum Step: Hashable {
        case welcome
        case emulators
        case emulator(Emulator)
        case appearance
        case done
    }

    /// What the open panel is choosing. It outlives the panel; see `EmulatorSettings`.
    private enum PickTarget {
        case app(Emulator)
        case folder(GameSystem, Emulator)
    }

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    @State private var step = Step.welcome
    /// Which way the last move went, so the steps slide in from the right side.
    @State private var isGoingBack = false
    /// The applications and folders found on this Mac, as the steps change them.
    @State private var draft: LibrarySettings
    @State private var selected: Set<Emulator>
    /// The emulators whose step was passed with the arrow.
    @State private var configured: Set<Emulator> = []
    /// Shown on every window as soon as it is chosen, and kept only when setup ends.
    @State private var appearance: Appearance
    @State private var pickTarget: PickTarget?
    @State private var isPicking = false

    private static let appType = UTType("com.apple.application-bundle") ?? .application
    private static let windowWidth: CGFloat = 720
    /// The boxes of an emulator's step take 60% of the window's width.
    private static let boxWidth = windowWidth * 0.6

    init(model: LibraryModel) {
        self.model = model
        let found = model.settings
        _draft = State(initialValue: found)
        _selected = State(initialValue: Set(Emulator.allCases.filter { found.appPath(for: $0) != nil }))
        _appearance = State(initialValue: model.appearance)
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                // A step taller than the room above the buttons scrolls; a shorter one stays in the middle.
                ScrollView {
                    VStack(spacing: 0) {
                        content
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.top, 36)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(step)
                .transition(.asymmetric(
                    insertion: .move(edge: isGoingBack ? .leading : .trailing).combined(with: .opacity),
                    removal: .move(edge: isGoingBack ? .trailing : .leading).combined(with: .opacity)
                ))
            }
            .clipped()
            bottomBar
        }
        // The steps fill the whole window, title bar included, which a fixed height would leave short by the title bar.
        .frame(width: Self.windowWidth)
        .frame(minHeight: 648, idealHeight: 648, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            Button("Skip") { finish() }
                .buttonStyle(.borderless)
                .padding(.top, 12)
                .padding(.trailing, 18)
        }
        .ignoresSafeArea()
        .onChange(of: appearance) { appearance.apply() }
        // One importer for every choice. Two importers on the same view do not both present reliably.
        .fileImporter(isPresented: $isPicking, allowedContentTypes: allowedTypes) { result in
            guard let target = pickTarget, case .success(let url) = result else { return }
            pickTarget = nil
            let path = PathList.normalize(url.path)
            switch target {
            case .app(let emulator):
                draft.appPaths[emulator.rawValue] = path
            case .folder(let system, let emulator):
                let folder = SourceFolder(system: system, path: path, emulator: emulator)
                if !path.isEmpty, !draft.folders.contains(folder) { draft.folders.append(folder) }
            }
        }
    }

    // MARK: - Steps

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome:
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 144, height: 144)
            heading("Nostalgia", "Set up the emulators you play with.")
                .padding(.top, 12)
        case .emulators:
            heading("Choose Your Emulators", "The ones found on your Mac are already selected.")
            emulatorChoice
                .padding(.top, 28)
        case .emulator(let emulator):
            EmulatorIcon(emulator: emulator, path: draft.appPath(for: emulator), size: 56)
            heading(emulator.displayName, ListFormatter.localizedString(byJoining: emulator.systems.map(\.title)))
                .padding(.top, 12)
            VStack(alignment: .leading, spacing: 14) {
                appBlock(emulator)
                ForEach(emulator.systems) { system in
                    folderBlock(system, emulator)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(width: Self.boxWidth)
            .padding(.top, 20)
        case .appearance:
            heading("Choose an Appearance", "Automatic follows the appearance of your Mac.")
            AppearancePicker(selection: $appearance)
                .padding(.top, 28)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            heading("Setup Complete", "Start playing with Nostalgia.")
                .padding(.top, 16)
        }
    }

    private func heading(_ title: String, _ line: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.largeTitle.bold())
            Text(line)
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    /// Back, from the second step on, and the way on, two round buttons side by side in the middle of the bottom edge.
    private var bottomBar: some View {
        HStack(spacing: 16) {
            if step != .welcome {
                Button {
                    back()
                } label: {
                    StepButtonLabel(title: "Back", systemImage: "arrow.left", isProminent: false)
                }
                .buttonStyle(StepButtonStyle())
                .keyboardShortcut("[", modifiers: .command)
                .help("Back")
            }
            let nextTitle = step == .done ? "Start Playing" : "Continue"
            Button {
                next()
            } label: {
                StepButtonLabel(title: nextTitle, systemImage: "arrow.right", isProminent: true)
            }
            .buttonStyle(StepButtonStyle())
            .keyboardShortcut(.defaultAction)
            .help(nextTitle)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 28)
        .padding(.top, 8)
    }

    private var emulatorChoice: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 36, verticalSpacing: 14) {
            let emulators = Emulator.allCases
            ForEach(Array(stride(from: 0, to: emulators.count, by: 2)), id: \.self) { index in
                GridRow {
                    ForEach(emulators[index..<min(index + 2, emulators.count)]) { emulator in
                        Toggle(isOn: Binding(
                            get: { selected.contains(emulator) },
                            set: { isOn in
                                if isOn { selected.insert(emulator) } else { selected.remove(emulator) }
                            }
                        )) {
                            Text(emulator.displayName)
                            Text(ListFormatter.localizedString(byJoining: emulator.systems.map(\.title)))
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
    }

    /// A title over a box, as a group in a grouped form. Inside, text and controls keep their usual leading alignment.
    private func box(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .padding(.leading, 4)
            GroupBox {
                VStack(alignment: .leading, spacing: 8, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
        }
    }

    private func appBlock(_ emulator: Emulator) -> some View {
        box(emulator.isCommandLine ? "Program" : "Application") {
            HStack(spacing: 8) {
                if let path = draft.appPath(for: emulator), !path.isEmpty {
                    pathText(path)
                } else {
                    Text("Not found")
                        .foregroundStyle(.red)
                }
                Spacer(minLength: 8)
                Button("Choose…") { pick(.app(emulator)) }
            }
        }
    }

    private func folderBlock(_ system: GameSystem, _ emulator: Emulator) -> some View {
        box("\(system.title) Folders") {
            let folders = draft.folders.filter { $0.system == system && $0.emulator == emulator }
            if folders.isEmpty {
                Text("No folder")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(folders) { folder in
                    HStack(spacing: 8) {
                        pathText(folder.path)
                        Spacer(minLength: 8)
                        Button {
                            draft.folders.removeAll { $0 == folder }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                }
            }
            Button("Add Folder…") { pick(.folder(system, emulator)) }
        }
    }

    private func pathText(_ path: String) -> some View {
        Text((path as NSString).abbreviatingWithTildeInPath)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(.secondary)
            .help(path)
    }

    // MARK: - Moving on

    /// The emulators chosen in the second step, in the order of Settings.
    private var queue: [Emulator] {
        Emulator.allCases.filter(selected.contains)
    }

    private func next() {
        let following: Step
        switch step {
        case .welcome:
            following = .emulators
        case .emulators:
            following = queue.first.map(Step.emulator) ?? .appearance
        case .emulator(let emulator):
            configured.insert(emulator)
            let rest = queue.drop { $0 != emulator }.dropFirst()
            following = rest.first.map(Step.emulator) ?? .appearance
        case .appearance:
            following = .done
        case .done:
            finish()
            return
        }
        isGoingBack = false
        withAnimation(.easeInOut(duration: 0.3)) { step = following }
    }

    private func back() {
        let previous: Step
        switch step {
        case .welcome:
            return
        case .emulators:
            previous = .welcome
        case .emulator(let emulator):
            let before = queue.prefix { $0 != emulator }
            previous = before.last.map(Step.emulator) ?? .emulators
        case .appearance:
            previous = queue.last.map(Step.emulator) ?? .emulators
        case .done:
            previous = .appearance
        }
        isGoingBack = true
        withAnimation(.easeInOut(duration: 0.3)) { step = previous }
    }

    /// Ends setup with the emulators whose step was passed, and shows the main window.
    private func finish() {
        // An emulator passed and then unchecked on the way back is not kept.
        model.finishSetup(draft, configured: configured.intersection(selected), appearance: appearance)
        openWindow(id: "main")
        dismissWindow(id: "setup")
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
}

/// A round button with an arrow. The title is not shown; it names the button for VoiceOver and the tooltip.
private struct StepButtonLabel: View {
    var title: String
    var systemImage: String
    var isProminent: Bool

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isProminent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: 44, height: 44)
            .background(Circle().fill(isProminent ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.secondary)))
            .accessibilityLabel(title)
    }
}

/// Dims the button while it is pressed.
private struct StepButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
