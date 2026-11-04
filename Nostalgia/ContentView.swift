import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: LibraryModel
    @FocusState private var searchFocused: Bool
    @State private var sortOrder = [KeyPathComparator(\Game.title)]
    @State private var listClaim = 0
    @State private var searchOwnsFocus = false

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
                Button("Play") { model.launchSelected() }
                    .disabled(model.selection.isEmpty)
                SettingsLink {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
            }
        }
        .alert(
            "Couldn't start",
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
            LaunchKeyMonitor(listClaim: listClaim, searchOwnsFocus: searchOwnsFocus) {
                model.launchSelected()
            } onArrow: { delta in
                moveSelection(by: delta)
            } onTableClick: {
                searchFocused = false
            } onSearchClick: {
                searchOwnsFocus = true
            }
        }
        .onAppear {
            model.focusSearch = {
                searchOwnsFocus = true
                searchFocused = true
            }
        }
        .task(id: model.isScanning) {
            guard !model.isScanning, model.selection.isEmpty, let first = displayed.first else { return }
            model.selection = [first.id]
            searchFocused = false
            listClaim += 1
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
            TextField("Search", text: $model.query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .frame(width: 220)
            Spacer(minLength: 0)
            Picker("System", selection: $model.systemFilter) {
                Text("All systems").tag(GameSystem?.none)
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
                TableColumn("Game", value: \.title)
                TableColumn("System", value: \.systemTitle)
                    .width(min: 120, ideal: 150)
                TableColumn("Format", value: \.format)
                    .width(min: 64, ideal: 80)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .contextMenu(forSelectionType: Game.ID.self) { ids in
                Button("Play") { model.launch(ids: ids) }
                Button("Show in Finder") { model.reveal(ids: ids) }
            } primaryAction: { ids in
                model.launch(ids: ids)
            }

            if displayed.isEmpty && !model.isScanning {
                ContentUnavailableView(
                    model.games.isEmpty ? "No games" : "No results",
                    systemImage: "opticaldisc",
                    description: Text(
                        model.games.isEmpty
                            ? "Folders are read from the emulators already installed. You can change them in Settings."
                            : "Try another name or another system."
                    )
                )
            }
        }
    }

    private func moveSelection(by delta: Int) -> Int? {
        let rows = displayed
        guard !rows.isEmpty else { return nil }
        let current = rows.firstIndex { model.selection.contains($0.id) } ?? -1
        let next = min(max(current + delta, 0), rows.count - 1)
        model.selection = [rows[next].id]
        return next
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
    var listClaim: Int
    var searchOwnsFocus: Bool
    var onLaunch: () -> Void
    var onArrow: (Int) -> Int?
    var onTableClick: () -> Void
    var onSearchClick: () -> Void

    func makeNSView(context: Context) -> LaunchKeyView {
        LaunchKeyView(onLaunch: onLaunch, onArrow: onArrow, onTableClick: onTableClick, onSearchClick: onSearchClick)
    }

    func updateNSView(_ nsView: LaunchKeyView, context: Context) {
        nsView.onLaunch = onLaunch
        nsView.onArrow = onArrow
        nsView.onTableClick = onTableClick
        nsView.onSearchClick = onSearchClick
        nsView.searchOwnsFocus = searchOwnsFocus
        guard nsView.appliedClaim != listClaim else { return }
        nsView.appliedClaim = listClaim
        nsView.claimListFocus()
    }
}

private final class LaunchKeyView: NSView {
    var onLaunch: () -> Void
    var onArrow: (Int) -> Int?
    var onTableClick: () -> Void
    var onSearchClick: () -> Void
    var searchOwnsFocus = false
    var appliedClaim = 0
    private var monitors: [Any] = []
    private var claimAttempts = 0

    init(
        onLaunch: @escaping () -> Void,
        onArrow: @escaping (Int) -> Int?,
        onTableClick: @escaping () -> Void,
        onSearchClick: @escaping () -> Void
    ) {
        self.onLaunch = onLaunch
        self.onArrow = onArrow
        self.onTableClick = onTableClick
        self.onSearchClick = onSearchClick
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        guard window != nil else { return }
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKey(event)
        })
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.handleClick(event) ?? event
        })
    }

    func claimListFocus() {
        claimAttempts = 0
        tryClaimListFocus()
    }

    private func tryClaimListFocus() {
        guard !searchOwnsFocus else { return }
        claimAttempts += 1
        if focusList() || claimAttempts >= 6 { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.tryClaimListFocus()
        }
    }

    private func handleClick(_ event: NSEvent) -> NSEvent {
        guard event.window === window, let content = window?.contentView else { return event }
        let point = content.convert(event.locationInWindow, from: nil)
        guard let hit = content.hitTest(point) else { return event }
        if let table = enclosingTable(hit) {
            window?.makeFirstResponder(table)
            onTableClick()
            return event
        }
        if enclosingTextField(hit) != nil {
            onSearchClick()
        }
        return event
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard event.window === window else { return event }
        if window?.firstResponder is NSTextView { return event }
        if event.keyCode == 126 || event.keyCode == 125 {
            let delta = event.keyCode == 126 ? -1 : 1
            if let row = onArrow(delta), let table = findTable(in: window?.contentView) as? NSTableView {
                table.scrollRowToVisible(row)
            }
            return nil
        }
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard isReturn, flags.isEmpty || flags == .numericPad else { return event }
        onLaunch()
        return nil
    }

    @discardableResult
    private func focusList() -> Bool {
        guard let window, let table = findTable(in: window.contentView) else { return false }
        window.makeFirstResponder(table)
        return window.firstResponder === table
    }

    private func findTable(in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view is NSTableView { return view }
        for subview in view.subviews {
            if let found = findTable(in: subview) { return found }
        }
        return nil
    }

    private func enclosingTable(_ view: NSView) -> NSView? {
        var current: NSView? = view
        while let candidate = current {
            if candidate is NSTableView { return candidate }
            current = candidate.superview
        }
        return nil
    }

    private func enclosingTextField(_ view: NSView) -> NSView? {
        var current: NSView? = view
        while let candidate = current {
            if candidate is NSTextField { return candidate }
            current = candidate.superview
        }
        return nil
    }

    deinit {
        monitors.forEach(NSEvent.removeMonitor)
    }
}
