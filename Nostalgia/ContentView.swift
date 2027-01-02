import AppKit
import Combine
import SwiftUI

enum LibraryLayout: String, Hashable {
    case grid
    case list
    /// Saved under the layout's first name, so a choice made before the rename is kept.
    case boxFlow = "coverFlow"
}

struct ContentView: View {
    @Bindable var model: LibraryModel
    @Environment(\.openSettings) private var openSettings
    /// The last layout chosen, kept across launches.
    @AppStorage("nostalgia.layout") private var layout = LibraryLayout.list
    /// A new value gives the list a new table, so a reset shows the default columns at their default widths.
    @State private var tableGeneration = 0
    @State private var gridColumns = 1
    /// The window's width, which is the grid's width once the inspector is hidden.
    @State private var windowWidth: CGFloat = 0
    @State private var layoutSwitches = 0
    /// The layout being switched away from. It stays mounted while it fades, so it follows the column's width like the new one.
    @State private var fadingLayout: LibraryLayout?
    /// The grid is mounted, transparent, for the switch about to start; see `prepareGrid(_:)`.
    @State private var isPreparingGrid = false
    /// Box Flow is mounted, transparent, until its boxes are drawn and the switch to it starts.
    @State private var isPreparingBoxFlow = false
    @State private var searchFocused = false
    @State private var systemPickerWidth: CGFloat = 88
    @State private var sortOrder = [KeyPathComparator(\Game.title)]
    @State private var columns = ListColumns.load()
    @State private var columnChanges = 0
    @State private var listClaim = 0
    /// Counts the times the list is asked to bring the selected game to its middle.
    @State private var listCenter = 0
    /// Whether the list has been made again for the window on screen; see `rebuildListOnceShown()`.
    @State private var listRebuiltForWindow = false
    /// The layout the window opens in is in place: the list centered, or Box Flow's boxes drawn. The window waits for it
    /// to fade in; see `LaunchKeyView.openIfReady()`.
    @State private var isContentReady = false
    @State private var awaitsListCenter = false
    @State private var searchOwnsFocus = false
    @State private var inset = InsetWidth()
    @State private var isReturningToList = false
    @State private var monitors = MonitorFrame.connected()
    /// Files are being dragged over the library.
    @State private var isDropTargeted = false

    private var displayed: [Game] {
        model.filteredGames.sorted(using: sortOrder)
    }

    private var selectedGame: Game? {
        displayed.first { model.selection.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            library
            Divider()
            statusBar
        }
        // The whole window takes the drop, and the mask covers the list or the grid, not the inspector beside the list.
        .overlay {
            if isDropTargeted {
                DropMask()
            }
        }
        .animation(.easeOut(duration: 0.15), value: isDropTargeted)
        .frame(minWidth: minimumWidth, minHeight: 440)
        .navigationTitle("Nostalgia")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                layoutPicker
            }
            ToolbarItemGroup(placement: .primaryAction) {
                searchField
            }
            inspectorInset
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
        .alert(
            model.dropReport?.title ?? "",
            isPresented: Binding(
                get: { model.dropReport != nil },
                set: { if !$0 { model.dropReport = nil } }
            )
        ) {
            if model.dropReport?.offersSettings == true {
                Button("Open Settings") { openSettings() }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text(model.dropReport?.message ?? "")
        }
        .sheet(isPresented: Binding(
            get: { model.pendingDrop != nil },
            set: { if !$0 { model.cancelDrop() } }
        )) {
            DropSystemSheet(choices: model.pendingDrop ?? []) { choices in
                model.confirmDrop(choices)
            } onCancel: {
                model.cancelDrop()
            }
        }
        .background {
            LaunchKeyMonitor(
                listClaim: listClaim,
                listCenter: listCenter,
                columnChanges: columnChanges,
                isRunning: model.isRunning,
                displayMenu: displayMenu,
                searchOwnsFocus: searchOwnsFocus,
                isWide: layout != .list,
                isGrid: layout == .grid,
                selectedRow: displayed.firstIndex { model.selection.contains($0.id) },
                isContentReady: isContentReady
            ) {
                model.launchSelected()
            } onArrow: { arrow in
                moveSelection(arrow)
            } onTableClick: {
                searchOwnsFocus = false
                searchFocused = false
            } onSearchClick: {
                searchOwnsFocus = true
            } onInspectorWidth: { width in
                guard abs(inset.width - width) > 0.5 else { return }
                inset.width = width
            } onWindowShown: {
                rebuildListOnceShown()
            } onListCentered: {
                guard awaitsListCenter else { return }
                awaitsListCenter = false
                isContentReady = true
            }
        }
        .background(DefaultWindowFrame(resets: model.viewResets))
        .task {
            // Once the window has settled.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled, layout != .boxFlow { await BoxFlowWarmUp.run() }
        }
        .onChange(of: model.viewResets) {
            isPreparingBoxFlow = false
            if layout != .list { returnToList { layout = .list } }
            sortOrder = [KeyPathComparator(\Game.title)]
            columns = TableColumnCustomization<Game>()
            ListColumns.save(columns)
            ColumnShares.reset()
            tableGeneration += 1
            Task {
                // The new table is in the window on the next pass; its column rules apply then.
                try? await Task.sleep(for: .milliseconds(100))
                columnChanges += 1
                listClaim += 1
            }
        }
        .onChange(of: layout) { _, layout in
            isContentReady = true
            layoutSwitches += 1
            let switchNumber = layoutSwitches
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                if layoutSwitches == switchNumber { fadingLayout = nil }
            }
            guard layout == .list else { return }
            // The list takes the keyboard even after a search, so its selected row has the accent color and not gray.
            searchOwnsFocus = false
            searchFocused = false
            listClaim += 1
        }
        .onAppear {
            monitors = MonitorFrame.connected()
            model.focusSearch = {
                searchOwnsFocus = true
                searchFocused = true
            }
            model.showLayout = { newLayout in
                withAnimation(.easeInOut(duration: 0.3)) { layoutSelection.wrappedValue = newLayout }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            monitors = MonitorFrame.connected()
        }
        .task(id: model.isScanning) {
            guard !model.isScanning, let first = displayed.first else { return }
            if model.selection.isEmpty {
                model.selection = [first.id]
            } else if listCenter == 0 {
                // The game selected at the last launch is back; the list opens with it in the middle.
                listCenter += 1
            } else {
                return
            }
            searchFocused = false
            listClaim += 1
        }
        .inspector(isPresented: Binding(get: { layout == .list }, set: { _ in })) {
            InspectorView(game: selectedGame, model: model) { game in
                model.reveal(ids: [game.id])
            } onOpenEmulator: { emulator in
                model.openEmulator(emulator)
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    playMenu
                }
                // Play and Settings are two groups, 8 points apart like the layout switch and search.
                if #available(macOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                }
                ToolbarItem(placement: .primaryAction) {
                    settingsLink
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.addDropped(urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .onChange(of: model.importRuns) {
            // The first of the games just added, in the order the list or the grid shows them, is selected and in view.
            let added = Set(model.importedGames)
            guard let first = displayed.first(where: { added.contains($0.id) }) else { return }
            model.selection = [first.id]
            searchOwnsFocus = false
            searchFocused = false
            listCenter += 1
            listClaim += 1
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
    }

    /// The toolbar always has room for all its items, or macOS folds Play and Settings into an overflow menu. Beside the
    /// inspector they sit over it; without it the content holds them too. The wider minimum waits for the inspector to
    /// finish sliding out, since until then it would push the window wider.
    private var minimumWidth: CGFloat {
        layout != .list && fadingLayout == nil && !isReturningToList ? 860 : 680
    }

    /// Mounts the grid without animation, so it scrolls to the selected game before the switch starts. A lazy grid first
    /// makes the cells at its top, and those it drops during an animation stay on screen until the animation ends.
    private func prepareGrid(_ change: @escaping () -> Void) {
        guard !isPreparingGrid else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isPreparingGrid = true }
        DispatchQueue.main.async {
            change()
            isPreparingGrid = false
        }
    }

    /// Starts the switch once Box Flow has drawn its boxes.
    private func showPreparedBoxFlow() {
        guard isPreparingBoxFlow else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            fadingLayout = layout
            layout = .boxFlow
            isPreparingBoxFlow = false
        }
    }

    private func prepareBoxFlow() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isPreparingBoxFlow = true }
    }

    /// The wider minimum goes first and the inspector comes in once the window has the narrower one. Together they add
    /// up, and the window grows to hold both. One pass was not always enough for the window to have it.
    private func returnToList(_ change: @escaping () -> Void) {
        isReturningToList = true
        func proceed(_ attempt: Int) {
            DispatchQueue.main.async {
                let window = NSApp.windows.first { $0.identifier?.rawValue == "main" }
                if let window, window.contentMinSize.width > 680, attempt < 20 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { proceed(attempt + 1) }
                    return
                }
                change()
                isReturningToList = false
            }
        }
        proceed(0)
    }

    /// Play with the display choices behind its own menu indicator, like Safari's sidebar button.
    /// While an emulator runs it stays the same control, so the divider and the width stay too:
    /// the icon becomes Stop and the toolbar swaps the indicator for a red light (see `RunningLightView`).
    private var playMenu: some View {
        Menu {
            Picker("Display", selection: displaySelection) {
                Text("Window").tag(LaunchDisplay.window)
                ForEach(monitors) { monitor in
                    Text(monitor.menuTitle(among: monitors))
                        .tag(LaunchDisplay.fullScreen(monitor: monitor.number))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label(model.isRunning ? "Stop" : "Play", systemImage: model.isRunning ? "stop.fill" : "play.fill")
                .labelStyle(.iconOnly)
        } primaryAction: {
            if model.isRunning {
                model.stop()
            } else {
                model.launchSelected()
            }
        }
        // SwiftUI keeps the menu it first made for a toolbar item, with the check where it was then, so Play is made
        // again when the choice or the monitors change.
        .id(displayMenu)
        .help(model.isRunning ? "Stop" : "Play")
        .accessibilityLabel(model.isRunning ? "Stop" : "Play")
        .disabled(!model.isRunning && model.selection.isEmpty)
        // Without it, the toolbar can squeeze the icon segment to its minimum at launch, and it stays squeezed.
        .fixedSize()
        .frame(width: playWidth)
    }

    /// The width Play settles at. The toolbar can measure it before its menu indicator has its place, and keeps that
    /// narrower measure: Play then runs over the gap, and its glass joins that of Settings. Before macOS 26 there is no glass.
    private var playWidth: CGFloat? {
        if #available(macOS 26.0, *) { 79 } else { nil }
    }

    /// What the display menu shows: the monitors, and the choice with the check.
    private var displayMenu: DisplayMenu {
        DisplayMenu(selection: model.launchDisplay.resolved(screenCount: monitors.count), monitors: monitors)
    }

    private var displaySelection: Binding<LaunchDisplay> {
        Binding(
            get: { model.launchDisplay.resolved(screenCount: monitors.count) },
            set: { model.setLaunchDisplay($0) }
        )
    }

    private var settingsLink: some View {
        SettingsLink {
            Image(systemName: "gearshape")
        }
        .help("Settings")
    }

    private var layoutPicker: some View {
        Picker("Layout", selection: layoutSelection.animation(.easeInOut(duration: 0.3))) {
            Image(systemName: "list.bullet")
                .accessibilityLabel("List")
                .tag(LibraryLayout.list)
            Image(systemName: "square.grid.2x2")
                .accessibilityLabel("Grid")
                .tag(LibraryLayout.grid)
            Image(systemName: "square.stack.3d.down.right")
                .accessibilityLabel("Box Flow")
                .tag(LibraryLayout.boxFlow)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .mask { SegmentGaps(count: 3) }
        .help("Layout")
    }

    /// Marks the old layout as fading in the same transaction as the switch, so it is never removed and inserted again.
    private var layoutSelection: Binding<LibraryLayout> {
        Binding(
            // The layout switch answers the click at once, while Box Flow is being prepared.
            get: { isPreparingBoxFlow ? .boxFlow : layout },
            set: { newLayout in
                if newLayout != .boxFlow { isPreparingBoxFlow = false }
                guard newLayout != layout else { return }
                if newLayout == .boxFlow, fadingLayout != .boxFlow {
                    if !isPreparingBoxFlow { prepareBoxFlow() }
                    return
                }
                if newLayout == .grid, fadingLayout != .grid {
                    prepareGrid {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            fadingLayout = layout
                            layout = .grid
                        }
                    }
                    return
                }
                guard newLayout == .list else {
                    fadingLayout = layout
                    layout = newLayout
                    return
                }
                returnToList {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        fadingLayout = layout
                        layout = .list
                    }
                }
            }
        )
    }

    /// The text always leaves room for the clear button: the field editor keeps its width while typing.
    private static let clearButtonWidth: CGFloat = 18

    private var searchField: some View {
        InsetSearchField(text: $model.query, isFocused: $searchFocused, trailingInset: systemPickerWidth + 8 + Self.clearButtonWidth)
            .overlay(alignment: .trailing) {
                Menu {
                    Picker("System", selection: $model.systemFilter) {
                        Text("All systems").tag(GameSystem?.none)
                        ForEach(model.enabledSystems) { system in
                            Text(system.title).tag(Optional(system))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    HStack(spacing: 5) {
                        Text(model.systemFilter?.title ?? "All systems")
                            .font(.system(size: NSFont.systemFontSize(for: .small) + 1))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("System")
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { systemPickerWidth = $0 }
                .padding(.trailing, 6)
            }
            .overlay(alignment: .trailing) {
                if !model.query.isEmpty {
                    clearSearchButton
                        .padding(.trailing, systemPickerWidth + 6)
                }
            }
            .frame(width: 280)
    }

    /// Empties the search and leaves the keyboard in the field.
    private var clearSearchButton: some View {
        Button {
            model.query = ""
            searchOwnsFocus = true
            searchFocused = true
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: Self.clearButtonWidth, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Clear Search")
        .accessibilityLabel("Clear Search")
    }

    /// Blank width between the system filter and Play. Play and Settings stay on the trailing edge of the sidebar.
    /// While the inspector slides it follows it frame by frame, so the layout switch and search move in step with it.
    /// In the grid it narrows to 1 point: at 0 the toolbar keeps the old width, and without the item search joins Play's group.
    @ToolbarContentBuilder
    private var inspectorInset: some ToolbarContent {
        let item = ToolbarItem(placement: .primaryAction) {
            InsetSpacer(inset: inset)
        }
        if #available(macOS 26.0, *) {
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var library: some View {
        ZStack {
            if layout == .list || fadingLayout == .list {
                table
                    .opacity(layout == .list ? 1 : 0)
                    .allowsHitTesting(layout == .list)
            }
            if layout == .grid || fadingLayout == .grid || isPreparingGrid {
                GameGrid(
                    games: displayed,
                    selection: $model.selection,
                    columnCount: $gridColumns,
                    finalWidth: windowWidth,
                    isShown: layout == .grid || isPreparingGrid,
                    canLaunch: !model.isRunning,
                    onLaunch: { model.launch(ids: $0) },
                    onReveal: { model.reveal(ids: $0) }
                )
                .opacity(layout == .grid ? 1 : 0)
                .allowsHitTesting(layout == .grid)
            }
            if layout == .boxFlow || fadingLayout == .boxFlow || isPreparingBoxFlow {
                BoxFlow(
                    games: displayed,
                    selection: $model.selection,
                    finalWidth: windowWidth,
                    canLaunch: !model.isRunning,
                    onLaunch: { model.launch(ids: $0) },
                    onReveal: { model.reveal(ids: $0) },
                    onDrawn: {
                        isContentReady = true
                        showPreparedBoxFlow()
                    }
                )
                .opacity(layout == .boxFlow ? 1 : 0)
                .allowsHitTesting(layout == .boxFlow)
            }

            if displayed.isEmpty && !model.isScanning {
                ContentUnavailableView(
                    model.visibleGames.isEmpty ? "No games" : "No results",
                    systemImage: "opticaldisc",
                    description: Text(
                        model.visibleGames.isEmpty
                            ? "Folders are read from the emulators already installed. You can change them in Settings."
                            : "Try another name or another system."
                    )
                )
            }
        }
    }

    private var table: some View {
        Table(displayed, selection: $model.selection, sortOrder: $sortOrder, columnCustomization: $columns) {
            TableColumn("Year", value: \.yearText)
                .width(min: 48, ideal: 48)
                .customizationID("year")
            TableColumn("Game", value: \.title)
                .width(min: 180, ideal: 300)
                .customizationID("game")
                .disabledCustomizationBehavior(.visibility)
            TableColumn("Developer", value: \.developerText)
                .width(min: 110, ideal: 166)
                .customizationID("developer")
            TableColumn("System", value: \.systemTitle)
                .width(min: 110, ideal: 122)
                .customizationID("system")
            TableColumn("Publisher", value: \.publisherText)
                .width(min: 110, ideal: 170)
                .customizationID("publisher")
                .defaultVisibility(.hidden)
            TableColumn("Genre", value: \.genreText)
                .width(min: 90, ideal: 140)
                .customizationID("genre")
                .defaultVisibility(.hidden)
            TableColumn("Last Played", value: \.lastPlayedOrder) { game in
                Text(game.lastPlayedText)
            }
                .width(min: 90, ideal: 110)
                .customizationID("lastPlayed")
                .defaultVisibility(.hidden)
            TableColumn("Emulator", value: \.emulatorText)
                .width(min: 80, ideal: 100)
                .customizationID("emulator")
                .defaultVisibility(.hidden)
            TableColumn("Format", value: \.format)
                .width(min: 64, ideal: 72)
                .customizationID("format")
                .defaultVisibility(.hidden)
            TableColumn("File", value: \.fileName)
                .width(min: 140, ideal: 240)
                .customizationID("file")
                .defaultVisibility(.hidden)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .id(tableGeneration)
        .onChange(of: columns) { _, columns in
            ListColumns.save(columns)
            columnChanges += 1
        }
        .contextMenu(forSelectionType: Game.ID.self) { ids in
            Button("Play") { model.launch(ids: ids) }
                .disabled(model.isRunning)
            Button("Show in Finder") { model.reveal(ids: ids) }
        } primaryAction: { ids in
            model.launch(ids: ids)
        }
    }

    /// Returns the newly selected row, or nil when the key is not a move in this layout.
    private func moveSelection(_ arrow: ArrowKey) -> Int? {
        let delta: Int
        switch (layout, arrow) {
        case (.boxFlow, .up), (.boxFlow, .down): return nil
        case (_, .up): delta = layout == .grid ? -gridColumns : -1
        case (_, .down): delta = layout == .grid ? gridColumns : 1
        case (.grid, .left), (.boxFlow, .left): delta = -1
        case (.grid, .right), (.boxFlow, .right): delta = 1
        case (.list, .left), (.list, .right): return nil
        }
        let rows = displayed
        guard !rows.isEmpty else { return nil }
        let current = rows.firstIndex { model.selection.contains($0.id) } ?? -1
        let next = min(max(current + delta, 0), rows.count - 1)
        model.selection = [rows[next].id]
        return next
    }

    /// A table made before the window is on screen never gets the toolbar's soft edge: scrolled to the selected game at
    /// launch, its rows showed sharp under the toolbar above a header with a solid fill. Switching to the grid and back
    /// made a new table and fixed it, so the list is made again once the window first shows, then centered.
    private func rebuildListOnceShown() {
        guard !listRebuiltForWindow else { return }
        listRebuiltForWindow = true
        guard layout == .list else {
            // Box Flow tells when its boxes are drawn.
            if layout == .grid { isContentReady = true }
            return
        }
        tableGeneration += 1
        Task {
            // The new table is in the window on the next pass; its column rules apply then.
            try? await Task.sleep(for: .milliseconds(100))
            columnChanges += 1
            awaitsListCenter = true
            listCenter += 1
            listClaim += 1
        }
    }

    private var statusBar: some View {
        HStack {
            Text(model.countText)
            Spacer(minLength: 16)
            if model.isBusy {
                // A small spinner is 1pt taller than the callout line; no height keeps the bar from growing while it turns.
                ProgressView()
                    .controlSize(.small)
                    .frame(height: 0)
            }
            Text(model.statusText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// Everything but the thin gaps between equal segments, where macOS draws a separator beside the ones not selected.
/// The selected segment's highlight never reaches the gaps, so nothing else is cut.
private struct SegmentGaps: Shape {
    var count: Int

    func path(in rect: CGRect) -> Path {
        // Room around the control, so nothing it draws past its edges is cut.
        let room: CGFloat = 20
        var path = Path()
        var start = rect.minX - room
        for index in 1...count {
            // The separator is 1 point wide from the boundary on; the gap leaves half a point on each side.
            let end = index == count ? rect.maxX + room : rect.minX + rect.width * CGFloat(index) / CGFloat(count) - 0.5
            path.addRect(CGRect(x: start, y: rect.minY - room, width: end - start, height: rect.height + room * 2))
            start = end + 2
        }
        return path
    }
}

/// The inset's width changes on every frame while the inspector slides. Only `InsetSpacer` reads it,
/// so those frames update the spacer and not the whole window's view.
@Observable
final class InsetWidth {
    /// Until it is measured, what it comes to beside an inspector of the usual width. A first width that doesn't fit
    /// the narrowest window leaves Play and Settings out of the toolbar for good.
    var width: CGFloat = 189
}

/// Covers the window while files are dragged over it, with the dashed outline of a place to drop them.
private struct DropMask: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor))
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .padding(16)
            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(Color.accentColor)
                Text("Drop Games Here")
                    .font(.title2.weight(.semibold))
                Text("Each game goes in its emulator's folder.")
                    .foregroundStyle(.secondary)
            }
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

/// Asks the system of each dropped game that could be more than one; the first of its systems is chosen.
private struct DropSystemSheet: View {
    @State var choices: [DropChoice]
    let onAdd: ([DropChoice]) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose a System")
                .font(.headline)
            Text("These files could be games for more than one system.")
                .foregroundStyle(.secondary)
            Form {
                ForEach($choices) { $choice in
                    if choice.match.isSure {
                        LabeledContent(choice.match.url.lastPathComponent, value: choice.system.title)
                    } else {
                        Picker(choice.match.url.lastPathComponent, selection: $choice.system) {
                            ForEach(choice.match.systems) { system in
                                Text(system.title).tag(system)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Add Games") { onAdd(choices) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .frame(minHeight: 240)
    }
}

private struct InsetSpacer: View {
    var inset: InsetWidth

    var body: some View {
        Color.clear
            .frame(width: max(1, inset.width))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

enum ArrowKey {
    case up
    case down
    case left
    case right
}

private struct LaunchKeyMonitor: NSViewRepresentable {
    var listClaim: Int
    var listCenter: Int
    var columnChanges: Int
    var isRunning: Bool
    var displayMenu: DisplayMenu
    var searchOwnsFocus: Bool
    /// The grid or Box Flow, which take the whole window without the inspector.
    var isWide: Bool
    var isGrid: Bool
    var selectedRow: Int?
    var isContentReady: Bool
    var onLaunch: () -> Void
    var onArrow: (ArrowKey) -> Int?
    var onTableClick: () -> Void
    var onSearchClick: () -> Void
    var onInspectorWidth: (CGFloat) -> Void
    var onWindowShown: () -> Void
    var onListCentered: () -> Void

    func makeNSView(context: Context) -> LaunchKeyView {
        LaunchKeyView(
            onLaunch: onLaunch,
            onArrow: onArrow,
            onTableClick: onTableClick,
            onSearchClick: onSearchClick,
            onInspectorWidth: onInspectorWidth
        )
    }

    func updateNSView(_ nsView: LaunchKeyView, context: Context) {
        nsView.onLaunch = onLaunch
        nsView.onArrow = onArrow
        nsView.onTableClick = onTableClick
        nsView.onSearchClick = onSearchClick
        nsView.onInspectorWidth = onInspectorWidth
        nsView.onWindowShown = onWindowShown
        nsView.onListCentered = onListCentered
        nsView.isRunning = isRunning
        nsView.displayMenu = displayMenu
        nsView.searchOwnsFocus = searchOwnsFocus
        nsView.selectedRow = selectedRow
        nsView.isContentReady = isContentReady
        // The grid first: a switch to a wide layout reads it.
        nsView.isGrid = isGrid
        nsView.isWide = isWide
        if nsView.appliedColumnChanges != columnChanges {
            nsView.appliedColumnChanges = columnChanges
            DispatchQueue.main.async { nsView.applyColumnRules() }
        }
        if nsView.appliedCenter != listCenter {
            nsView.appliedCenter = listCenter
            if !isWide { nsView.centerSelectedRow() }
        }
        guard nsView.appliedClaim != listClaim else { return }
        nsView.appliedClaim = listClaim
        nsView.claimListFocus()
    }
}

private final class LaunchKeyView: NSView {
    var onLaunch: () -> Void
    var onArrow: (ArrowKey) -> Int?
    var onTableClick: () -> Void
    var onSearchClick: () -> Void
    var onInspectorWidth: (CGFloat) -> Void
    var onWindowShown: () -> Void = {}
    /// The list has the selected game in its middle, or has none to bring there.
    var onListCentered: () -> Void = {}
    private var windowShown = false
    /// The window opens transparent and fades in once the toolbar and the layout are in place.
    private enum Opening { case waiting, hidden, done }
    private var opening = Opening.waiting
    var isContentReady = false {
        didSet { if isContentReady != oldValue { openIfReady() } }
    }
    private let runningLight = RunningLightView()
    private let columnFitter = ColumnFitter()
    var isRunning = false {
        didSet { if isRunning != oldValue { showRunningLight() } }
    }
    /// Play is made again when this changes, and the new control needs the running light too.
    var displayMenu: DisplayMenu? {
        didSet { if displayMenu != oldValue { showRunningLight() } }
    }
    var searchOwnsFocus = false
    /// The selected game's row in the list, taken from the library: a table just put back in the window takes its selection later.
    var selectedRow: Int?
    /// The grid scrolls under the title bar; Box Flow doesn't, so it never shows the frosted edge.
    var isGrid = false {
        didSet {
            guard isGrid != oldValue else { return }
            clipGridUnderToolbar()
            if isWide { fitTitlebarBackground() }
        }
    }
    /// The inspector is hidden, for the grid or Box Flow.
    var isWide = false {
        didSet {
            if isWide != oldValue {
                columnFitter.isPaused = isWide
                layoutSwitchEnd = CACurrentMediaTime() + 0.8
                holdFinalColumns()
                fitTitlebarBackground()
                holdToolbarGlass()
                coverInspectorEdge()
                fitListBackdrops()
                // Opened in the grid, there is no crossfade to wait for.
                if opening == .done { holdGridPocket() }
                showRunningLight()
                if !isWide { centerSelectedRow() }
            }
        }
    }
    private weak var heldGlassLayer: CALayer?
    private var savedGlassActions: [String: any CAAction]?
    private var glassHoldGeneration = 0
    private var columnHoldGeneration = 0
    private weak var observedGridClip: NSClipView?
    private var gridScrollObserver: NSObjectProtocol?
    private var gridScrolled = false
    private weak var edgeCover: NSView?
    private var pocketHoldGeneration = 0
    private var pocketHoldEnd: CFTimeInterval = 0
    var appliedClaim = 0
    var appliedCenter = 0
    var appliedColumnChanges = 0
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var claimAttempts = 0
    /// Until then, a missing inspector or Play is measured again. One retry is pending at a time.
    private var widthRetryDeadline: CFTimeInterval = 0
    private var widthRetryPending = false
    /// Play moves while the toolbar lays out its items, so a changed width is measured again until it holds.
    private var lastInspectorWidth: CGFloat?
    private var widthCheckPending = false
    private var widthChecks = 0
    private var trailingRoom: CGFloat?
    /// How much wider the inset is than the inspector's share, so search ends as far from the inspector as from the layout switch.
    private var searchGapExtra: CGFloat = 0
    /// The inspector's width when shown, kept while it slides in or out.
    private var openInspectorWidth: CGFloat = 0
    private var layoutSwitchEnd: CFTimeInterval = 0

    init(
        onLaunch: @escaping () -> Void,
        onArrow: @escaping (ArrowKey) -> Int?,
        onTableClick: @escaping () -> Void,
        onSearchClick: @escaping () -> Void,
        onInspectorWidth: @escaping (CGFloat) -> Void
    ) {
        self.onLaunch = onLaunch
        self.onArrow = onArrow
        self.onTableClick = onTableClick
        self.onSearchClick = onSearchClick
        self.onInspectorWidth = onInspectorWidth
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
        hideUntilReady()
        if let keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self else { return event }
            return self.handleKey(event)
        }) {
            monitors.append(keyMonitor)
        }
        if let clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            self?.handleClick(event) ?? event
        }) {
            monitors.append(clickMonitor)
        }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSSplitView.didResizeSubviewsNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, (note.object as? NSView)?.window === self.window else { return }
            self.reportInspectorWidth()
            self.hideMainTitlebarBackground()
            self.revealEdgeCover()
            // The grid may join the window between the scheduled passes; each frame of the slide hides its pocket too.
            if self.isGrid, CACurrentMediaTime() < self.pocketHoldEnd { self.setGridPocketHidden(true) }
        })
        // Closed by Reset Nostalgia and opened again after setup, the window comes back with the same views, so this
        // method doesn't run again, while AppKit shows the main column's title bar background once more.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.window?.occlusionState.contains(.visible) == true else { return }
                self.settleWindow()
                if !self.windowShown {
                    self.windowShown = true
                    self.onWindowShown()
                }
            }
        })
        settleWindow()
    }

    /// At launch the toolbar moves the layout switch and search as it is measured, the list jumps to the selected game,
    /// and the covers come in, each at its own time. None of it shows: the whole window fades in after it.
    private func hideUntilReady() {
        guard opening == .waiting, let window else { return }
        opening = .hidden
        // Not quite 0: macOS draws no frames of Box Flow in a window it takes for invisible.
        window.alphaValue = 0.01
        // Whatever is still missing by then, the window shows.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.fadeWindowIn() }
    }

    /// The toolbar is in place once two measures of the inset agree.
    private func openIfReady() {
        guard opening == .hidden, isContentReady, trailingRoom != nil, lastInspectorWidth != nil,
              widthChecks == 0, !widthCheckPending
        else { return }
        fadeWindowIn()
    }

    private func fadeWindowIn() {
        guard opening == .hidden, let window else { return }
        opening = .done
        // Opened in the grid, the frosted edge is there from the first frame.
        hideMainTitlebarBackground()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 1
        }
    }

    /// Places the toolbar inset, the title bar background, and the running light for the window as it is now shown.
    private func settleWindow() {
        widthRetryDeadline = CACurrentMediaTime() + 10
        widthChecks = 0
        reportInspectorWidth()
        fitTitlebarBackground()
        showRunningLight()
    }

    /// Play is a two-segment `NSSegmentedControl`: the icon, a divider, then the menu indicator.
    /// While an emulator runs, the indicator is turned off and the light sits centered in its segment.
    /// SwiftUI may update the control when its icon changes, so this runs once now and once after it settles.
    private func showRunningLight() {
        tunePlayControl()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.tunePlayControl()
        }
    }

    private func tunePlayControl() {
        guard let window,
              let play = playItemView(in: window),
              let control = firstSubview(of: NSSegmentedControl.self, in: play),
              control.segmentCount == 2
        else {
            runningLight.removeFromSuperview()
            return
        }
        if control.showsMenuIndicator(forSegment: 1) == isRunning {
            control.setShowsMenuIndicator(!isRunning, forSegment: 1)
        }
        guard isRunning else {
            runningLight.removeFromSuperview()
            return
        }
        let side = RunningLightView.side
        let center = CGPoint(x: control.bounds.width * 3 / 4, y: control.bounds.midY)
        runningLight.frame = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        // The halo stops a point short of Play's nearest edge, which here is its trailing edge or its top and bottom.
        runningLight.haloRadius = max(RunningLightView.side / 2, min(control.bounds.width / 4, control.bounds.height / 2) - 1)
        runningLight.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        if runningLight.superview !== control {
            control.addSubview(runningLight)
        }
    }

    /// The main column's title bar background is as wide as the window and sits in front of the inspector's glass,
    /// so it is hidden in the list. In the grid it carries the frosted edge, shown once the grid has scrolled from the top.
    private func fitTitlebarBackground() {
        hideMainTitlebarBackground()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.hideMainTitlebarBackground()
        }
        // The last one comes once the switch is over.
        for delay in [0.65, 0.85] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.hideMainTitlebarBackground()
            }
        }
    }

    /// Back in the list, the columns are as wide as they will be beside the inspector until it has slid in.
    private func holdFinalColumns() {
        columnHoldGeneration += 1
        let generation = columnHoldGeneration
        guard !isWide, openInspectorWidth > 0, let window else {
            columnFitter.finalWidth = nil
            return
        }
        columnFitter.finalWidth = window.frame.width - openInspectorWidth
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.columnHoldGeneration == generation else { return }
            self.columnFitter.finalWidth = nil
        }
    }

    /// Switching layouts makes the toolbar's glass container crossfade every group, which reads as a blink.
    /// While the layout switches, the container's effects layer runs no implicit transition, so the groups stay put.
    private func holdToolbarGlass() {
        guard let effects = toolbarGlassEffectsLayer() else { return }
        if heldGlassLayer !== effects {
            heldGlassLayer = effects
            savedGlassActions = effects.actions
        }
        var actions = savedGlassActions ?? [:]
        actions["sublayers"] = NSNull()
        effects.actions = actions
        glassHoldGeneration += 1
        let generation = glassHoldGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.glassHoldGeneration == generation, let held = self.heldGlassLayer else { return }
            held.actions = self.savedGlassActions
            self.heldGlassLayer = nil
            self.savedGlassActions = nil
        }
    }

    private func toolbarGlassEffectsLayer() -> CALayer? {
        guard let frame = window?.contentView?.superview,
              let toolbar = firstSubview(named: "NSToolbarView", in: frame),
              let container = firstSubview(named: "NSGlassContainerView", in: toolbar)
        else { return nil }
        return container.layer?.sublayers?.first { NSStringFromClass(type(of: $0)).hasSuffix("EffectsLayer") }
    }

    private func firstSubview(named name: String, in view: NSView) -> NSView? {
        if NSStringFromClass(type(of: view)) == name { return view }
        for subview in view.subviews {
            if let match = firstSubview(named: name, in: subview) { return match }
        }
        return nil
    }

    /// As the inspector slides out for the grid, the window server keeps drawing its top leading corner for a few frames:
    /// a grey block, the toolbar's height and about 42 points wide, stays where the inspector's edge was.
    /// It sits under the title bar, so a block of the content's material in the title bar, behind the toolbar's groups,
    /// covers it for that moment and then fades. The block shows only once the inspector's edge has slid past it,
    /// so it never hides the inspector itself.
    private func coverInspectorEdge() {
        edgeCover?.removeFromSuperview()
        edgeCover = nil
        guard isWide, let window, let frame = window.contentView?.superview,
              let titlebar = firstSubview(named: "NSTitlebarView", in: frame),
              let toolbar = firstSubview(named: "NSToolbarView", in: titlebar),
              let inspector = widestVerticalSplit(in: window.contentView)?.arrangedSubviews.last,
              !inspector.isHidden
        else { return }
        let edge = inspector.convert(inspector.bounds, to: titlebar).minX
        // The content's material, as the window shows it: in the dark appearance it is tinted by the desktop,
        // which a fixed color does not follow. It blends behind the window, so it can't pick up the block it covers.
        let cover = NSVisualEffectView(frame: NSRect(x: edge - 2, y: 0, width: 56, height: titlebar.bounds.height))
        cover.material = .contentBackground
        cover.blendingMode = .behindWindow
        cover.state = .followsWindowActiveState
        cover.isHidden = true
        titlebar.addSubview(cover, positioned: .below, relativeTo: toolbar)
        edgeCover = cover
        // In case the slide reports no frame past the block.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak cover] in
            cover?.isHidden = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self, weak cover] in
            guard let cover else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.15
                cover.animator().alphaValue = 0
            }, completionHandler: {
                cover.removeFromSuperview()
                if self?.edgeCover === cover { self?.edgeCover = nil }
            })
        }
    }

    /// Leaving the list, SwiftUI fades it out inside a translucent group. There, the list's own background and its
    /// header's scroll pocket render lighter than the content in the dark appearance, so the toolbar's strip brightens
    /// for the fade and the block over the inspector's edge shows against it. They are hidden while the list fades out,
    /// where the window's own material shows the same, and shown again for the list.
    private func fitListBackdrops() {
        guard let scroll = findTable(in: window?.contentView)?.enclosingScrollView else { return }
        for view in scroll.subviews {
            let name = NSStringFromClass(type(of: view))
            guard view is NSVisualEffectView || name.contains("NSScrollPocket") else { continue }
            view.isHidden = isWide
        }
        clipRowsUnderHeader(of: scroll)
    }

    /// Without its pocket, the list fading out would show the rows scrolled under the toolbar and the column header,
    /// sharp and over the header's titles, so they are not drawn.
    private func clipRowsUnderHeader(of scroll: NSScrollView) {
        let clip = scroll.contentView
        guard isWide, let header = (scroll.documentView as? NSTableView)?.headerView else {
            clip.layer?.mask = nil
            return
        }
        let top = clip.convert(header.bounds, from: header).maxY
        let mask = CALayer()
        mask.backgroundColor = .black
        // Wider and taller than the list, which widens as the inspector slides out.
        mask.frame = CGRect(x: clip.bounds.minX - 5000, y: top, width: 20000, height: 10000)
        clip.layer?.mask = mask
    }

    /// The list fading in has no soft edge yet either, so its rows under the toolbar and the header come in once it has.
    private func holdRowsUnderHeader(of scroll: NSScrollView) {
        let clip = scroll.contentView
        guard !isWide, let header = (scroll.documentView as? NSTableView)?.headerView else { return }
        let top = clip.convert(header.bounds, from: header).maxY
        let mask = CALayer()
        let rows = CALayer()
        rows.backgroundColor = .black
        let under = CALayer()
        under.backgroundColor = .black
        under.opacity = 0
        mask.addSublayer(rows)
        mask.addSublayer(under)
        // The mask moves with the rows as they scroll, so it is placed around where the list stands now.
        mask.frame = CGRect(x: clip.bounds.minX - 5000, y: top - 5000, width: 20000, height: 15000)
        under.frame = CGRect(x: 0, y: 0, width: 20000, height: 5000)
        rows.frame = CGRect(x: 0, y: 5000, width: 20000, height: 10000)
        clip.layer?.mask = mask
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak clip] in
            guard let clip, clip.layer?.mask === mask else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.2)
            CATransaction.setCompletionBlock {
                MainActor.assumeIsolated { if clip.layer?.mask === mask { clip.layer?.mask = nil } }
            }
            under.opacity = 1
            CATransaction.commit()
        }
    }

    /// macOS takes the frosted edge apart while the inspector slides back in, and the covers under the toolbar would
    /// show sharp until the grid has faded out, so a grid being left is not drawn there.
    private func clipGridUnderToolbar() {
        guard let scroll = observedGridClip?.superview as? NSScrollView else { return }
        guard !isGrid else {
            scroll.layer?.mask = nil
            return
        }
        let top = scroll.contentInsets.top
        let mask = CALayer()
        mask.backgroundColor = .black
        mask.frame = CGRect(x: 0, y: scroll.isFlipped ? top : 0, width: 10000, height: scroll.bounds.height - top)
        scroll.layer?.mask = mask
    }

    /// The grid fades in inside the same kind of translucent group, where its scroll pocket under the toolbar renders
    /// lighter too. It is hidden until the switch is over.
    private func holdGridPocket() {
        guard isGrid else { return }
        pocketHoldGeneration += 1
        let generation = pocketHoldGeneration
        pocketHoldEnd = CACurrentMediaTime() + 0.65
        // The grid is in the window only after this update.
        for delay in [0.0, 0.02, 0.05] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.pocketHoldGeneration == generation else { return }
                self.setGridPocketHidden(true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
            self?.releaseGridPocket(generation: generation)
        }
    }

    /// Shows the grid's scroll pocket again. While the list is still in the window, even faded out, the pocket renders
    /// lighter and the covers under the toolbar pale for a few frames, so it waits for the list to go.
    private func releaseGridPocket(generation: Int, attempt: Int = 0) {
        guard pocketHoldGeneration == generation else { return }
        guard attempt >= 50 || findTable(in: window?.contentView) == nil else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                self?.releaseGridPocket(generation: generation, attempt: attempt + 1)
            }
            return
        }
        setGridPocketHidden(false)
    }

    private func setGridPocketHidden(_ hidden: Bool) {
        guard let window,
              let scroll = firstScrollView(in: window.contentView, where: {
                  NSStringFromClass(type(of: $0)).contains("HostingScrollView")
                      && $0.convert($0.bounds, to: nil).minX < 1
                      && $0.bounds.width > window.frame.width / 2
              })
        else { return }
        for view in scroll.subviews where NSStringFromClass(type(of: view)).contains("NSScrollPocket") {
            view.isHidden = hidden
        }
    }

    /// Shows the block over the inspector's old edge once the sliding inspector has cleared it.
    private func revealEdgeCover() {
        guard let cover = edgeCover, cover.isHidden, let superview = cover.superview,
              let inspector = widestVerticalSplit(in: window?.contentView)?.arrangedSubviews.last
        else { return }
        let edge = inspector.isHidden ? CGFloat.infinity : inspector.convert(inspector.bounds, to: superview).minX
        if edge >= cover.frame.maxX { cover.isHidden = false }
    }

    private func hideMainTitlebarBackground() {
        guard let window, let split = widestVerticalSplit(in: window.contentView) else { return }
        var backgrounds = split.subviews
        // Since macOS 27.2 the background sits in the title bar container instead of the split view.
        if let frame = window.contentView?.superview,
           let container = firstSubview(named: "NSTitlebarContainerView", in: frame) {
            backgrounds += container.subviews
        }
        backgrounds = backgrounds.filter {
            NSStringFromClass(type(of: $0)) == "NSTitlebarBackgroundView" && $0.convert($0.bounds, to: nil).minX < 1
        }
        if isGrid { observeGridScroll() }
        let shown = isGrid && gridScrolled
        let isSwitching = CACurrentMediaTime() < layoutSwitchEnd
        backgrounds.forEach { clipToMainColumn($0, whileSwitching: isSwitching) }
        for view in backgrounds where view.isHidden == shown || view.alphaValue != (shown ? 1 : 0) {
            if shown, isSwitching {
                // At once: the grid fading in is never sharp under the toolbar.
                view.isHidden = false
                view.alphaValue = 1
            } else if shown {
                view.alphaValue = 0
                view.isHidden = false
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    view.animator().alphaValue = 1
                }
            } else {
                view.isHidden = true
                view.alphaValue = 0
            }
        }
    }

    /// The title bar background is as wide as the window. While the inspector slides, it stops at the inspector's edge.
    private func clipToMainColumn(_ background: NSView, whileSwitching: Bool) {
        guard whileSwitching, let inspector = widestVerticalSplit(in: window?.contentView)?.arrangedSubviews.last,
              !inspector.isHidden
        else {
            background.layer?.mask = nil
            return
        }
        let edge = inspector.convert(inspector.bounds, to: background).minX
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let mask = background.layer?.mask ?? CALayer()
        mask.backgroundColor = .black
        mask.frame = CGRect(x: 0, y: -100, width: max(0, edge), height: background.bounds.height + 200)
        background.layer?.mask = mask
        CATransaction.commit()
    }

    /// The grid's scroll view, watched so the title bar background shows only once the grid has scrolled.
    private func observeGridScroll() {
        guard let window,
              let scroll = firstScrollView(in: window.contentView, where: {
                  NSStringFromClass(type(of: $0)).contains("HostingScrollView")
                      && $0.convert($0.bounds, to: nil).minX < 1
                      && $0.bounds.width > window.frame.width / 2
              })
        else { return }
        let clip = scroll.contentView
        guard clip !== observedGridClip else { return }
        if let gridScrollObserver { NotificationCenter.default.removeObserver(gridScrollObserver) }
        observedGridClip = clip
        clip.postsBoundsChangedNotifications = true
        gridScrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clip,
            queue: .main
        ) { [weak self] _ in
            self?.updateGridScrolled()
        }
        updateGridScrolled()
    }

    private func updateGridScrolled() {
        guard let clip = observedGridClip, let scroll = clip.superview as? NSScrollView else { return }
        let scrolled = clip.bounds.minY > -scroll.contentInsets.top + 0.5
        guard scrolled != gridScrolled else { return }
        gridScrolled = scrolled
        hideMainTitlebarBackground()
    }

    private func firstScrollView(in view: NSView?, where match: (NSScrollView) -> Bool) -> NSScrollView? {
        guard let view else { return nil }
        if let scroll = view as? NSScrollView, match(scroll) { return scroll }
        for subview in view.subviews {
            if let found = firstScrollView(in: subview, where: match) { return found }
        }
        return nil
    }

    private func reportInspectorWidth() {
        guard let window, let inspector = widestVerticalSplit(in: window.contentView)?.arrangedSubviews.last else {
            retryInspectorWidth()
            return
        }
        // The room Play and Settings take. It doesn't change as the inspector slides, so the last measure stands in
        // whenever Play can't be measured. A toolbar without room for all its items, as at launch, leaves Play at its
        // leading end, and that is no measure.
        if let play = playAnchor(in: window), play.convert(play.bounds, to: nil).minX > window.frame.width / 2 {
            if let room = roomFromPlay(play, in: window) { trailingRoom = room }
            if let extra = searchGapExtra(in: window, play: play) { searchGapExtra = extra }
        }
        guard let trailingRoom else {
            // The inset may be too wide for the toolbar to place Play. Without it Play is placed, and then measured.
            DispatchQueue.main.async { [weak self] in
                self?.onInspectorWidth(0)
            }
            retryInspectorWidth()
            return
        }
        // Once collapsed, the hidden inspector reports its full width again.
        let visible = inspector.isHidden ? 0 : inspector.frame.width
        // Opened in the grid, the inspector has not been shown yet, and that full width is the one it opens to.
        if inspector.isHidden, openInspectorWidth == 0 { openInspectorWidth = inspector.frame.width }
        let open = max(0, openInspectorWidth - trailingRoom + searchGapExtra)
        let width: CGFloat
        if CACurrentMediaTime() < layoutSwitchEnd, openInspectorWidth > 0 {
            // While the inspector slides, the inset shrinks or grows in step with it, from start to end.
            width = open * min(1, visible / openInspectorWidth)
        } else {
            if !inspector.isHidden { openInspectorWidth = visible }
            width = inspector.isHidden ? 0 : max(0, visible - trailingRoom + searchGapExtra)
        }
        DispatchQueue.main.async { [weak self] in
            self?.onInspectorWidth(width)
        }
        checkInspectorWidth(width)
    }

    /// From Play to the window's trailing edge. While the window is resized the toolbar can still be laid out for the
    /// width before, so Play is measured to the end of the last item, and only the small margin after it to the window.
    /// Measured to the window, a quick resize made the inset too wide, and Play and Settings fell out of the toolbar.
    private func roomFromPlay(_ play: NSView, in window: NSWindow) -> CGFloat? {
        guard let toolbar = firstSubview(named: "NSToolbarView", in: window.contentView?.superview ?? play) else { return nil }
        var end: CGFloat = 0
        func walk(_ view: NSView) {
            if NSStringFromClass(type(of: view)) == "NSToolbarItemViewer" { end = max(end, view.convert(view.bounds, to: nil).maxX) }
            view.subviews.forEach(walk)
        }
        walk(toolbar)
        let margin = window.frame.width - end
        guard margin >= 0, margin <= 12 else { return nil }
        return window.frame.width - play.convert(play.bounds, to: nil).minX
    }

    /// The toolbar leaves a narrower gap between search and the inset than between the layout switch and search.
    /// The difference is what the inset grows by, measured from the glass groups before Play.
    private func searchGapExtra(in window: NSWindow, play: NSView) -> CGFloat? {
        guard let toolbar = firstSubview(named: "NSToolbarView", in: window.contentView?.superview ?? play) else { return nil }
        let playMinX = play.convert(play.bounds, to: nil).minX
        var platters: [CGRect] = []
        var viewers: [CGRect] = []
        func walk(_ view: NSView, inPlatter: Bool) {
            let name = NSStringFromClass(type(of: view))
            let frame = view.convert(view.bounds, to: nil)
            if name == "NSToolbarPlatterView" { platters.append(frame) }
            if name == "NSToolbarItemViewer", !inPlatter { viewers.append(frame) }
            view.subviews.forEach { walk($0, inPlatter: inPlatter || name == "NSToolbarPlatterView") }
        }
        walk(toolbar, inPlatter: false)
        let before = platters.filter { $0.maxX <= playMinX }.sorted { $0.maxX < $1.maxX }
        guard before.count >= 2 else { return nil }
        let search = before[before.count - 1]
        let layoutSwitch = before[before.count - 2]
        guard let inset = viewers.filter({ $0.minX >= search.maxX - 0.5 && $0.maxX <= playMinX + 0.5 }).min(by: { $0.minX < $1.minX })
        else { return nil }
        return max(0, (search.minX - layoutSwitch.maxX) - (inset.minX - search.maxX))
    }

    private func retryInspectorWidth() {
        guard !widthRetryPending, CACurrentMediaTime() < widthRetryDeadline else { return }
        widthRetryPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.widthRetryPending = false
            self?.reportInspectorWidth()
        }
    }

    /// At launch the toolbar places Play again once the inset changes, and a split resize may not follow.
    /// A width that differs from the last one is measured again after the toolbar settles, until two agree.
    private func checkInspectorWidth(_ width: CGFloat) {
        defer { lastInspectorWidth = width }
        if let last = lastInspectorWidth, abs(last - width) <= 0.5 {
            widthChecks = 0
            openIfReady()
            return
        }
        guard CACurrentMediaTime() >= layoutSwitchEnd, !widthCheckPending, widthChecks < 10 else { return }
        widthChecks += 1
        widthCheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.widthCheckPending = false
            self?.reportInspectorWidth()
        }
    }

    private func playAnchor(in window: NSWindow) -> NSView? {
        guard let play = playItemView(in: window) else { return nil }
        return play.superview ?? play
    }

    /// Play is the only toolbar item whose two-segment control has a menu on its second segment, the display menu.
    /// The layout switch has two segments and no menu. This holds in the list and the grid, running or not.
    private func playItemView(in window: NSWindow) -> NSView? {
        window.toolbar?.items.lazy.compactMap(\.view).first { view in
            guard view.bounds.width > 1,
                  let control = self.firstSubview(of: NSSegmentedControl.self, in: view),
                  control.segmentCount == 2
            else { return false }
            return control.menu(forSegment: 1) != nil
        }
    }

    private func firstSubview<T: NSView>(of type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews {
            if let match = firstSubview(of: type, in: subview) { return match }
        }
        return nil
    }

    private func widestVerticalSplit(in view: NSView?) -> NSSplitView? {
        guard let view else { return nil }
        var best: NSSplitView?
        func walk(_ view: NSView) {
            if let split = view as? NSSplitView, split.isVertical, split.arrangedSubviews.count >= 2 {
                if best == nil || split.bounds.width > (best?.bounds.width ?? 0) {
                    best = split
                }
            }
            view.subviews.forEach(walk)
        }
        walk(view)
        return best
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

    /// Back from the grid, and at launch, the selected game sits in the middle of the list.
    /// The table joins the window a few passes later, so it is tried again for up to a second.
    func centerSelectedRow(attempt: Int = 0) {
        guard let index = selectedRow else { return reportListCentered() }
        if let table = findTable(in: window?.contentView) as? NSTableView,
           let scroll = table.enclosingScrollView, index < table.numberOfRows {
            // Before the list has faded in, so its columns don't change in view.
            applyColumnRules()
            let clip = scroll.contentView
            let insets = clip.contentInsets
            let visible = clip.bounds.height - insets.top - insets.bottom
            let row = table.rect(ofRow: index)
            let lowest = -insets.top
            let highest = max(lowest, table.frame.height - clip.bounds.height + insets.bottom)
            let y = min(max(row.midY - visible / 2 - insets.top, lowest), highest)
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
            scroll.reflectScrolledClipView(clip)
            if CACurrentMediaTime() < layoutSwitchEnd { holdRowsUnderHeader(of: scroll) }
            reportListCentered()
            return
        }
        guard attempt < 100 else { return reportListCentered() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
            self?.centerSelectedRow(attempt: attempt + 1)
        }
    }

    /// On the next pass: the list can be centered during a view update, and the column rules asked for with it come first.
    private func reportListCentered() {
        DispatchQueue.main.async { [weak self] in self?.onListCentered() }
    }

    private func handleClick(_ event: NSEvent) -> NSEvent {
        guard event.window === window, let content = window?.contentView else { return event }
        let point = content.convert(event.locationInWindow, from: nil)
        let hit = content.hitTest(point) ?? toolbarHit(for: event, content: content)
        guard let hit else { return event }
        if let table = enclosingTable(hit) {
            window?.makeFirstResponder(table)
            onTableClick()
            return event
        }
        if enclosingTextField(hit) != nil {
            onSearchClick()
            return event
        }
        if isWide, window?.firstResponder is NSTextView {
            window?.makeFirstResponder(nil)
            onTableClick()
        }
        return event
    }

    private func toolbarHit(for event: NSEvent, content: NSView) -> NSView? {
        guard let frame = content.superview else { return nil }
        return frame.hitTest(frame.convert(event.locationInWindow, from: nil))
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard event.window === window else { return event }
        if window?.firstResponder is NSTextView { return event }
        let arrows: [UInt16: ArrowKey] = [126: .up, 125: .down, 123: .left, 124: .right]
        if let arrow = arrows[event.keyCode] {
            guard let row = onArrow(arrow) else { return arrow == .up || arrow == .down ? nil : event }
            if let table = findTable(in: window?.contentView) as? NSTableView {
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
        applyColumnRules()
        window.makeFirstResponder(table)
        return window.firstResponder === table
    }

    /// Runs after every change to the columns, since they can be moved and hidden.
    /// Only the first visible column loses its leading separator. The widths are the fitter's.
    func applyColumnRules() {
        guard let table = findTable(in: window?.contentView) as? NSTableView else { return }
        let first = table.tableColumns.first { !$0.isHidden }
        for column in table.tableColumns {
            if column === first {
                LeadingEdgeClip.apply(to: column.headerCell)
            } else {
                LeadingEdgeClip.remove(from: column.headerCell)
            }
        }
        columnFitter.attach(to: table)
        table.headerView?.needsDisplay = true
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
        observers.forEach(NotificationCenter.default.removeObserver)
    }
}

/// The first header cell draws a separator on its leading edge, against the table's inset. SwiftUI owns the cell class,
/// so the cell keeps its class and only loses the first points of each draw.
private enum LeadingEdgeClip {
    private static let width: CGFloat = 2
    private static let prefix = "NostalgiaLeadingEdgeClip_"

    static func apply(to cell: NSTableHeaderCell) {
        guard let original = object_getClass(cell) else { return }
        let originalName = NSStringFromClass(original)
        guard !originalName.hasPrefix(prefix) else { return }
        let name = prefix + originalName
        let subclass: AnyClass
        if let existing = NSClassFromString(name) {
            subclass = existing
        } else {
            guard let created = objc_allocateClassPair(original, name, 0) else { return }
            clip(#selector(NSCell.draw(withFrame:in:)), in: created, inheriting: original)
            objc_registerClassPair(created)
            subclass = created
        }
        object_setClass(cell, subclass)
    }

    static func remove(from cell: NSTableHeaderCell) {
        guard let current = object_getClass(cell), NSStringFromClass(current).hasPrefix(prefix),
              let original = class_getSuperclass(current)
        else { return }
        object_setClass(cell, original)
    }

    private static func clip(_ selector: Selector, in subclass: AnyClass, inheriting original: AnyClass) {
        guard let method = class_getInstanceMethod(original, selector) else { return }
        typealias Draw = @convention(c) (AnyObject, Selector, NSRect, NSView) -> Void
        let inherited = unsafeBitCast(method_getImplementation(method), to: Draw.self)
        let override: @convention(block) (AnyObject, NSRect, NSView) -> Void = { cell, frame, view in
            NSGraphicsContext.saveGraphicsState()
            var visible = frame
            visible.origin.x += width
            visible.size.width = max(0, visible.width - width)
            NSBezierPath(rect: visible).addClip()
            inherited(cell, selector, frame, view)
            NSGraphicsContext.restoreGraphicsState()
        }
        class_addMethod(subclass, selector, imp_implementationWithBlock(override), method_getTypeEncoding(method))
    }
}

/// A rounded-bezel text field whose text stops short of the trailing edge, so a control can sit inside it.
private struct InsetSearchField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var trailingInset: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isFocused: $isFocused)
    }

    func makeNSView(context: Context) -> InsetTextField {
        let field = InsetTextField()
        field.placeholderString = "Search"
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: InsetTextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.isFocused = $isFocused
        if field.stringValue != text {
            field.stringValue = text
        }
        if let cell = field.cell as? TrailingInsetCell, cell.trailingInset != trailingInset {
            cell.trailingInset = trailingInset
            field.needsDisplay = true
            field.window?.invalidateCursorRects(for: field)
        }
        if isFocused, !context.coordinator.wasFocused, let window = field.window {
            window.makeFirstResponder(field)
        }
        context.coordinator.wasFocused = isFocused
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var isFocused: Binding<Bool>
        var wasFocused = false

        init(text: Binding<String>, isFocused: Binding<Bool>) {
            self.text = text
            self.isFocused = isFocused
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            wasFocused = true
            if !isFocused.wrappedValue { isFocused.wrappedValue = true }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            wasFocused = false
            if isFocused.wrappedValue { isFocused.wrappedValue = false }
        }
    }
}

private final class InsetTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { TrailingInsetCell.self }
        set {}
    }
}

private final class TrailingInsetCell: NSTextFieldCell {
    var trailingInset: CGFloat = 0
    private let leadingInset: CGFloat = 4

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        inset(super.drawingRect(forBounds: rect))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        inset(super.titleRect(forBounds: rect))
    }

    /// AppKit puts the text cursor over the whole field, so the control inside it gets the arrow here.
    override func resetCursorRect(_ cellFrame: NSRect, in controlView: NSView) {
        let (control, text) = cellFrame.divided(atDistance: cellFrame.maxX - drawingRect(forBounds: cellFrame).maxX, from: .maxXEdge)
        controlView.addCursorRect(text, cursor: .iBeam)
        controlView.addCursorRect(control, cursor: .arrow)
    }

    private func inset(_ rect: NSRect) -> NSRect {
        var rect = rect
        rect.origin.x += leadingInset
        rect.size.width = max(0, rect.width - leadingInset - trailingInset)
        return rect
    }
}


/// Puts the window back to the size it first opens at, centered on its screen, when `resets` changes.
private struct DefaultWindowFrame: NSViewRepresentable {
    static let size = CGSize(width: 1039, height: 655)
    var resets: Int

    final class Coordinator {
        var resets = 0
    }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.resets = resets
        return coordinator
    }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard context.coordinator.resets != resets else { return }
        context.coordinator.resets = resets
        guard let window = view.window else { return }
        let content = NSRect(origin: .zero, size: Self.size)
        var frame = window.frameRect(forContentRect: content)
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        frame.origin = CGPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2)
        window.setFrame(frame, display: true, animate: true)
    }
}

/// The display menu beside Play, as it is now: the choice with the check, and the monitors to choose from.
private struct DisplayMenu: Hashable {
    var selection: LaunchDisplay
    var monitors: [MonitorFrame]
}

/// The list's columns as the user arranged them, kept across launches. The first time, the list shows
/// Year, Game, Developer, and System; Publisher, Genre, Last Played, Emulator, Format, and File can be
/// turned on from the header's menu.
private enum ListColumns {
    private static let key = "nostalgia.listColumns"

    static func load() -> TableColumnCustomization<Game> {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(TableColumnCustomization<Game>.self, from: data)
        else { return TableColumnCustomization<Game>() }
        return saved
    }

    static func save(_ columns: TableColumnCustomization<Game>) {
        guard let data = try? JSONEncoder().encode(columns) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
