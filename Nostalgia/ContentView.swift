import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: LibraryModel
    @FocusState private var searchFocused: Bool
    @State private var sortOrder = [KeyPathComparator(\Game.title)]

    private var displayed: [Game] {
        model.filteredGames.sorted(using: sortOrder)
    }

    private var selectedGame: Game? {
        displayed.first { model.selection.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            Divider()
            table
            Divider()
            statusBar
        }
        .frame(minWidth: 680, minHeight: 440)
        .navigationTitle("Nostalgia")
        .toolbar {
            ToolbarItemGroup {
                Button("Gioca") { model.launchSelected() }
                    .disabled(model.selection.isEmpty)
                SettingsLink {
                    Image(systemName: "gearshape")
                }
                .help("Impostazioni")
            }
        }
        .alert(
            "Impossibile avviare",
            isPresented: Binding(
                get: { model.launchError != nil },
                set: { if !$0 { model.launchError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.launchError ?? "")
        }
        .background {
            LaunchKeyMonitor { model.launchSelected() }
        }
        .onAppear {
            model.focusSearch = { searchFocused = true }
        }
        .inspector(isPresented: .constant(true)) {
            InspectorView(game: selectedGame) { game in
                model.launch(ids: [game.id])
            } onReveal: { game in
                model.reveal(ids: [game.id])
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 12) {
            TextField("Cerca", text: $model.query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .frame(width: 220)
            Spacer(minLength: 0)
            Picker("Sistema", selection: $model.systemFilter) {
                Text("Tutti i sistemi").tag(GameSystem?.none)
                ForEach(GameSystem.allCases) { system in
                    Text(system.title).tag(Optional(system))
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
        }
        .padding(12)
    }

    private var table: some View {
        ZStack {
            Table(displayed, selection: $model.selection, sortOrder: $sortOrder) {
                TableColumn("Gioco", value: \.title)
                TableColumn("Sistema", value: \.systemTitle)
                    .width(min: 120, ideal: 150)
                TableColumn("Formato", value: \.format)
                    .width(min: 64, ideal: 80)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .contextMenu(forSelectionType: Game.ID.self) { ids in
                Button("Gioca") { model.launch(ids: ids) }
                Button("Mostra nel Finder") { model.reveal(ids: ids) }
            } primaryAction: { ids in
                model.launch(ids: ids)
            }

            if displayed.isEmpty && !model.isScanning {
                ContentUnavailableView(
                    model.games.isEmpty ? "Nessun gioco" : "Nessun risultato",
                    systemImage: "opticaldisc",
                    description: Text(
                        model.games.isEmpty
                            ? "Le cartelle si leggono dagli emulatori già installati. Puoi cambiarle dalle Impostazioni."
                            : "Prova un altro nome o un altro sistema."
                    )
                )
            }
        }
    }

    private var statusBar: some View {
        HStack {
            Text(model.statusText)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct LaunchKeyMonitor: NSViewRepresentable {
    var onLaunch: () -> Void

    func makeNSView(context: Context) -> LaunchKeyView {
        LaunchKeyView(onLaunch: onLaunch)
    }

    func updateNSView(_ nsView: LaunchKeyView, context: Context) {
        nsView.onLaunch = onLaunch
    }
}

private final class LaunchKeyView: NSView {
    var onLaunch: () -> Void
    private var monitor: Any?

    init(onLaunch: @escaping () -> Void) {
        self.onLaunch = onLaunch
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) non è supportato")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            let isReturn = event.keyCode == 36 || event.keyCode == 76
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard isReturn, flags.isEmpty || flags == .numericPad else { return event }
            if self.window?.firstResponder is NSTextView { return event }
            self.onLaunch()
            return nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
