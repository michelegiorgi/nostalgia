import AppKit
import Observation

@MainActor
@Observable
final class LibraryModel {
    private static let defaultsKey = "nostalgia.librarySettings"
    private static let displayKey = "nostalgia.launchDisplay"
    private static let appearanceKey = "nostalgia.appearance"
    private static let lastSyncKey = "nostalgia.lastSync"
    private static let syncsAtLaunchKey = "nostalgia.syncsAtLaunch"
    /// Where Last Played was kept before the library had a file of its own. Read only when a game enters the library.
    private static let lastPlayedKey = "nostalgia.lastPlayed"

    private(set) var games: [Game] = []
    private(set) var settings: LibrarySettings
    var query = ""
    var systemFilter: GameSystem?
    var selection: Set<Game.ID> = [] {
        didSet {
            guard selection.count == 1, let id = selection.first, id != oldValue.first else { return }
            UserDefaults.standard.set(id, forKey: Self.selectedGameKey)
        }
    }
    /// The last game selected on its own, selected again at the next launch.
    private static let selectedGameKey = "nostalgia.selectedGame"
    private(set) var isScanning = false
    /// A rebuild or a sync after its scan: the details are being looked up, and how many covers are found so far.
    private(set) var isLookingUpDetails = false
    private(set) var coverProgress: CoverProgress?
    /// Counts the resets asked for in Settings. The window puts its layout, size, and list columns back to the defaults
    /// each time it changes.
    private(set) var viewResets = 0
    /// The fields being looked up again from the inspector, as "path|field".
    private(set) var refreshing: Set<String> = []
    /// When every emulator's folders were last scanned, by a sync or a rebuild. Nil before the first one.
    private(set) var lastSync: Date?
    private(set) var syncsAtLaunch: Bool
    /// The library was read from its file at this launch, and the sync that follows has not started yet.
    private var launchSyncIsDue = false
    var launchError: String?
    /// Games dropped on the window that could be more than one system, until the user chooses.
    var pendingDrop: [DropChoice]?
    /// What went wrong with the last drop, when something did.
    var dropReport: DropReport?
    /// Dropped games are being recognised or moved into their folders.
    private(set) var isImporting = false
    /// The games the last drop added, once the sync after it has them; `importRuns` counts those syncs.
    private(set) var importedGames: [Game.ID] = []
    private(set) var importRuns = 0
    var launchDisplay: LaunchDisplay
    private(set) var appearance: Appearance
    var focusSearch: () -> Void = {}
    /// Switches the window to a layout, as its layout switch does. The window sets it.
    var showLayout: (LibraryLayout) -> Void = { _ in }
    /// The game started from here, until its emulator quits.
    private(set) var runningGame: Game?
    var isRunning: Bool { runningGame != nil }
    /// True on a first launch, until the setup window is finished or skipped. The settings are then what was found
    /// on this Mac, and nothing is saved or scanned yet.
    private(set) var needsSetup = false
    /// Counts the resets from Settings. The setup window starts from its first step each time it changes, since
    /// SwiftUI keeps a closed window's state for the next time it opens.
    private(set) var setupRuns = 0

    private var scanGeneration = UUID()
    private var running: LaunchedEmulator?
    private var runningProcess: EmulatorProcess?
    private var stopAttempt = 0
    /// The value of `stopAttempt` when the current game started. Stop moves `stopAttempt` past it.
    private var launchAttempt = 0
    private var terminationObserver: NSObjectProtocol?

    init() {
        launchDisplay = LaunchDisplay(stored: UserDefaults.standard.string(forKey: Self.displayKey))
        lastSync = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date
        syncsAtLaunch = UserDefaults.standard.object(forKey: Self.syncsAtLaunchKey) as? Bool ?? true
        let storedAppearance = Appearance(stored: UserDefaults.standard.string(forKey: Self.appearanceKey))
        appearance = storedAppearance
        storedAppearance.apply()
        if var saved = Self.loadSaved() {
            // An emulator added after these settings were saved is found where it is usually installed.
            var found = false
            for emulator in Emulator.allCases where saved.appPaths[emulator.rawValue] == nil {
                if let path = ConfigImport.discover(emulator) {
                    saved.appPaths[emulator.rawValue] = path
                    found = true
                }
            }
            settings = saved
            if found { persist() }
        } else {
            settings = ConfigImport.load()
            needsSetup = true
        }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleIdentifier = application?.bundleIdentifier
            let bundlePath = application?.bundleURL?.path
            Task { @MainActor in
                self?.emulatorDidQuit(bundleIdentifier: bundleIdentifier, bundlePath: bundlePath)
            }
        }
        if let stored = LibraryStore.load() {
            games = stored
            launchSyncIsDue = !needsSetup
            if let id = UserDefaults.standard.string(forKey: Self.selectedGameKey), stored.contains(where: { $0.id == id }) {
                selection = [id]
            }
        } else if !needsSetup {
            rebuild()
        }
    }

    /// Ends the setup window with what it holds. Only the emulators whose step was passed are turned on and keep
    /// their folders; the others are off, as they would be from Settings.
    func finishSetup(_ draft: LibrarySettings, configured: Set<Emulator>, appearance: Appearance) {
        guard needsSetup else { return }
        setAppearance(appearance)
        var result = draft
        result.folders = draft.folders.filter { configured.contains($0.emulator) }
        result.disabledEmulators = Set(Emulator.allCases).subtracting(configured)
        settings = result
        needsSetup = false
        persist()
        sync()
    }

    /// Deletes everything Nostalgia keeps, as on a first launch: the library with its edits and Last Played, the covers
    /// and details it has found, and every setting. The settings become what this Mac has again, and setup is due.
    /// The windows are closed and setup opened by the caller.
    func resetEverything() {
        scanGeneration = UUID()
        isScanning = false
        isLookingUpDetails = false
        coverProgress = nil
        refreshing = []
        games = []
        selection = []
        query = ""
        systemFilter = nil
        launchError = nil
        lastSync = nil
        syncsAtLaunch = true
        launchSyncIsDue = false
        try? FileManager.default.removeItem(at: Self.supportFolder)
        clearDefaults()
        launchDisplay = LaunchDisplay(stored: nil)
        appearance = .automatic
        appearance.apply()
        settings = ConfigImport.load()
        needsSetup = true
        setupRuns += 1
    }

    /// Every value in the app's defaults, the window's place and the list's columns included.
    func clearDefaults() {
        guard let domain = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.removePersistentDomain(forName: domain)
    }

    private static var supportFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Nostalgia")
    }

    isolated deinit {
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
        }
    }

    /// The games of the emulators that are turned on.
    var visibleGames: [Game] {
        games.filter { settings.isEnabled($0.emulator) }
    }

    /// The systems the filter offers: those with an emulator that is turned on.
    var enabledSystems: [GameSystem] {
        GameSystem.allCases.filter { $0.emulators.contains(where: settings.isEnabled) }
    }

    var filteredGames: [Game] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return visibleGames.filter { game in
            if let systemFilter, game.system != systemFilter { return false }
            if needle.isEmpty { return true }
            return game.title.localizedStandardContains(needle) || game.fileName.localizedStandardContains(needle)
        }
    }

    var isUpdating: Bool { isScanning || isLookingUpDetails || coverProgress != nil }

    /// Any work running in the background: an update of the library, or a field of one game looked up again.
    var isBusy: Bool { isUpdating || isImporting || !refreshing.isEmpty }

    /// The library's update in the background, on the trailing side of the status bar, or the game being played
    /// when there is none. Empty with neither.
    var statusText: String {
        if isImporting { return "Adding games…" }
        if isScanning { return "Scanning folders…" }
        switch (isLookingUpDetails, coverProgress) {
        case (true, let covers?): return "Updating details and covers… \(covers.done) of \(covers.total)"
        case (true, nil): return "Updating game details…"
        case (false, let covers?): return "Finding covers… \(covers.done) of \(covers.total)"
        case (false, nil): return runningGame.map { "Playing \($0.title)" } ?? ""
        }
    }

    /// How many games the list shows, on the leading side of the status bar.
    var countText: String {
        let shown = filteredGames.count
        let total = visibleGames.count
        if shown == total {
            return countLabel(total)
        }
        return "\(shown) of \(countLabel(total))"
    }

    /// Scans the folders and looks up every game's details and cover from the start. Edits are lost; Last Played stays.
    func rebuild() {
        update(keepingKnown: false)
    }

    /// Adds the games found since the last sync, with their details and covers, and drops the ones whose file is gone.
    /// The games already in the library are left as they are. Given an emulator, only its folders are scanned
    /// and the other emulators' games stay as they are.
    func sync(_ emulator: Emulator? = nil) {
        update(keepingKnown: true, only: emulator)
    }

    /// Syncs once after a launch that opened a saved library, unless that is turned off or an update already runs.
    func syncAtLaunch() {
        guard launchSyncIsDue else { return }
        launchSyncIsDue = false
        guard syncsAtLaunch, !isUpdating, !isImporting else { return }
        update(keepingKnown: true, keepingUnreachable: true)
    }

    func setSyncsAtLaunch(_ syncs: Bool) {
        syncsAtLaunch = syncs
        UserDefaults.standard.set(syncs, forKey: Self.syncsAtLaunchKey)
    }

    /// `imported` are the boot files a drop just put in the folders; they are announced once the scan has them.
    /// `keepingUnreachable` keeps the games of a folder that can't be read, as on a disk that is not connected.
    private func update(
        keepingKnown: Bool,
        only emulator: Emulator? = nil,
        keepingUnreachable: Bool = false,
        imported: [String] = []
    ) {
        let folders = settings.folders.filter { folder in emulator.map { folder.emulator == $0 } ?? true }
        let mameApp = settings.appPath(for: .mame)
        let generation = UUID()
        scanGeneration = generation
        isScanning = true
        isLookingUpDetails = false
        coverProgress = nil
        Task {
            let (scanned, unreachable) = await Task.detached(priority: .userInitiated) {
                let scanned = Scanner.scan(folders: folders, mameApp: mameApp)
                let unreachable = keepingUnreachable ? folders.filter { folder in
                    (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == nil
                } : []
                return (scanned, unreachable)
            }.value
            guard scanGeneration == generation else { return }
            // Read after the scan, so an edit or a game played while it ran is kept.
            let known = Dictionary(games.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
            let played = Self.loadLastPlayed()
            var pending: [Game] = []
            let others = games.filter { game in
                if let emulator, game.emulator != emulator { return true }
                return unreachable.contains { folder in
                    folder.emulator == game.emulator && folder.system == game.system && game.path.hasPrefix(folder.path + "/")
                }
            }
            let otherPaths = Set(others.map(\.path))
            games = others + scanned.filter { !otherPaths.contains($0.path) }.map { game in
                if keepingKnown, let existing = known[game.path] { return existing }
                var fresh = game
                fresh.lastPlayed = known[game.path]?.lastPlayed ?? played[game.path]
                pending.append(fresh)
                return fresh
            }
            if !keepingKnown {
                for game in known.values { CoverStore.removeCustom(game.cover) }
            }
            selection = selection.filter { id in games.contains { $0.id == id } }
            isScanning = false
            save()
            if emulator == nil {
                let now = Date()
                lastSync = now
                UserDefaults.standard.set(now, forKey: Self.lastSyncKey)
            }
            if !imported.isEmpty {
                let ids = Set(games.map(\.id))
                importedGames = imported.filter(ids.contains)
                // A search or a system filter that hides every new game is cleared, so the first one can be shown.
                if !importedGames.isEmpty, !filteredGames.contains(where: { importedGames.contains($0.id) }) {
                    query = ""
                    systemFilter = nil
                }
                importRuns += 1
            }
            await lookUp(pending, generation: generation)
        }
    }

    /// Fills in the details of `pending` from the local sources and the cached snapshots, then finds the covers while
    /// the details are looked up again on the network. A cover is matched on the title, so it does not wait for them.
    private func lookUp(_ pending: [Game], generation: UUID) async {
        guard !pending.isEmpty else { return }
        isLookingUpDetails = true
        coverProgress = CoverProgress(done: 0, total: pending.count)
        await lookUpDetails(pending, generation: generation, allowNetwork: false)
        guard scanGeneration == generation else { return }
        // Downloaded once; a sync tries again after a failed download.
        await OpenVGDB.shared.prepare(retry: true)
        guard scanGeneration == generation else { return }
        async let covers: Void = findCovers(pending, generation: generation)
        async let details: Void = lookUpDetails(pending, generation: generation, allowNetwork: true)
        _ = await (covers, details)
    }

    private func lookUpDetails(_ pending: [Game], generation: UUID, allowNetwork: Bool) async {
        let duckStation = settings.appPath(for: .duckstation)
        let mameApp = settings.appPath(for: .mame)
        let found = await Task.detached(priority: .utility) {
            await GameDetailsLookup.lookup(pending, duckStationApp: duckStation, mameApp: mameApp, allowNetwork: allowNetwork)
        }.value
        guard scanGeneration == generation else { return }
        for index in games.indices {
            if let details = found[games[index].id] { games[index].details = details }
        }
        save()
        if allowNetwork { isLookingUpDetails = false }
    }

    /// Four at a time: the images come from GitHub one request each.
    private func findCovers(_ pending: [Game], generation: UUID) async {
        var remaining = pending[...]
        while !remaining.isEmpty {
            let batch = remaining.prefix(4)
            remaining = remaining.dropFirst(4)
            let covers = await withTaskGroup(of: (Game.ID, String?).self) { group in
                for game in batch {
                    group.addTask {
                        await Task.detached(priority: .utility) { (game.id, await CoverStore.file(for: game)) }.value
                    }
                }
                var covers: [Game.ID: String?] = [:]
                for await (id, cover) in group { covers[id] = cover }
                return covers
            }
            guard scanGeneration == generation else { return }
            for index in games.indices {
                if let cover = covers[games[index].id] { games[index].cover = cover }
            }
            coverProgress?.done += batch.count
        }
        save()
        coverProgress = nil
    }

    // MARK: - Editing

    func resetView() {
        viewResets += 1
    }

    func game(_ id: Game.ID) -> Game? {
        games.first { $0.id == id }
    }

    func isRefreshing(_ field: GameField, of id: Game.ID) -> Bool {
        refreshing.contains(Self.refreshKey(id, field))
    }

    /// Writes what the user typed in the inspector. An empty title is ignored; an empty detail becomes unknown,
    /// and a year that is not a number leaves the year as it was.
    func edit(_ field: GameField, of id: Game.ID, to text: String) {
        let value = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let known = value.isEmpty ? nil : value
        change(id) { game in
            switch field {
            case .title:
                if let known { game.title = known }
            case .year:
                if let known {
                    if let year = Int(known) { game.details.year = year }
                } else {
                    game.details.year = nil
                }
            case .developer: game.details.developer = known
            case .publisher: game.details.publisher = known
            case .genre: game.details.genre = known
            case .cover: break
            }
        }
    }

    /// Makes an image file the game's cover. A file that is not an image changes nothing.
    func setCover(of id: Game.ID, from url: URL) {
        Task {
            let stored = await Task.detached(priority: .userInitiated) { () -> String? in
                guard let data = try? Data(contentsOf: url), NSImage(data: data)?.isValid == true else { return nil }
                return CoverStore.storeCustom(data, fileExtension: url.pathExtension.lowercased())
            }.value
            guard let stored else { return }
            change(id) { game in
                CoverStore.removeCustom(game.cover)
                game.cover = stored
            }
        }
    }

    /// Looks up one field of one game again, as a rebuild would. The title goes back to the one the scan gives;
    /// the details and the cover are matched on the current title, so a corrected title can find a better match.
    func refresh(_ field: GameField, of id: Game.ID) {
        guard let game = game(id) else { return }
        let key = Self.refreshKey(id, field)
        guard refreshing.insert(key).inserted else { return }
        let duckStation = settings.appPath(for: .duckstation)
        let mameApp = settings.appPath(for: .mame)
        Task {
            defer { refreshing.remove(key) }
            switch field {
            case .title:
                let scanned = await Task.detached(priority: .userInitiated) { () -> Game? in
                    let stem = game.url.deletingPathExtension().lastPathComponent
                    let sets = game.emulator == .mame ? MameList.sets([stem], executable: mameApp) : nil
                    return Scanner.game(at: game.url, system: game.system, emulator: game.emulator, arcade: sets)
                }.value
                guard let scanned else { return }
                change(id) { game in
                    game.title = scanned.title
                    game.fullTitle = scanned.fullTitle
                }
            case .cover:
                let cover = await Task.detached(priority: .userInitiated) { await CoverStore.next(for: game, after: game.cover) }.value
                change(id) { game in
                    if game.cover != cover { CoverStore.removeCustom(game.cover) }
                    game.cover = cover
                }
            case .year, .developer, .publisher, .genre:
                let found = await Task.detached(priority: .userInitiated) {
                    await GameDetailsLookup.lookup([game], duckStationApp: duckStation, mameApp: mameApp, allowNetwork: true)[game.id]
                }.value ?? GameDetails()
                change(id) { game in
                    switch field {
                    case .year: game.details.year = found.year
                    case .developer: game.details.developer = found.developer
                    case .publisher: game.details.publisher = found.publisher
                    case .genre: game.details.genre = found.genre
                    case .title, .cover: break
                    }
                }
            }
        }
    }

    private func change(_ id: Game.ID, _ body: (inout Game) -> Void) {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return }
        var game = games[index]
        body(&game)
        guard game != games[index] else { return }
        games[index] = game
        save()
    }

    private func save() {
        LibraryStore.save(games)
    }

    private static func refreshKey(_ id: Game.ID, _ field: GameField) -> String {
        "\(id)|\(field.rawValue)"
    }

    /// Replaces the folders of one emulator's systems with the ones its configuration names, then syncs.
    /// The other emulators' folders and every application path stay as they are.
    func restoreDefaultFolders(for emulator: Emulator) {
        let fresh = ConfigImport.load().folders.filter { $0.emulator == emulator }
        var folders: [SourceFolder] = []
        var placed = false
        for folder in settings.folders {
            if folder.emulator == emulator {
                if !placed {
                    folders += fresh
                    placed = true
                }
            } else {
                folders.append(folder)
            }
        }
        if !placed { folders += fresh }
        guard folders != settings.folders else { return }
        settings.folders = folders
        persist()
        sync(emulator)
    }

    /// Turns an emulator on or off. Off hides its games and its systems; the library keeps them as they are.
    func setEnabled(_ emulator: Emulator, _ enabled: Bool) {
        guard settings.isEnabled(emulator) != enabled else { return }
        if enabled {
            settings.disabledEmulators.remove(emulator)
        } else {
            settings.disabledEmulators.insert(emulator)
            if let systemFilter, !systemFilter.emulators.contains(where: settings.isEnabled) { self.systemFilter = nil }
            selection = selection.filter { id in game(id).map { $0.emulator != emulator } ?? false }
        }
        persist()
    }

    func setAppPath(_ emulator: Emulator, path: String) {
        settings.appPaths[emulator.rawValue] = PathList.normalize(path)
        persist()
    }

    func restoreDefaultApp(_ emulator: Emulator) {
        if let path = ConfigImport.discover(emulator) {
            setAppPath(emulator, path: path)
        }
    }

    func addFolder(system: GameSystem, emulator: Emulator, path: String) {
        let folder = SourceFolder(system: system, path: PathList.normalize(path), emulator: emulator)
        guard !folder.path.isEmpty, !settings.folders.contains(folder) else { return }
        settings.folders.append(folder)
        persist()
        sync(emulator)
    }

    func removeFolder(_ folder: SourceFolder) {
        settings.folders.removeAll { $0 == folder }
        persist()
        sync(folder.emulator)
    }

    /// Recognises the games among files dropped on the window and puts them in their emulators' folders, then syncs.
    /// A game that could be more than one system waits in `pendingDrop` for the user to choose; see
    /// docs/adr/0015-drop-import.md.
    func addDropped(_ urls: [URL]) {
        guard !urls.isEmpty, !isImporting else { return }
        isImporting = true
        let mameApp = settings.appPath(for: .mame)
        Task {
            let matches = await Task.detached(priority: .userInitiated) {
                RomIdentifier.identify(dropped: urls, mameApp: mameApp)
            }.value
            let choices = matches.map { DropChoice(match: $0, system: $0.systems[0]) }
            if choices.isEmpty {
                isImporting = false
                dropReport = DropReport(title: "No games found", message: "None of these files is a game Nostalgia can run.")
            } else if choices.contains(where: { !$0.match.isSure }) {
                isImporting = false
                pendingDrop = choices
            } else {
                await place(choices)
            }
        }
    }

    /// Goes on with the games of `pendingDrop`, each with the system chosen for it.
    func confirmDrop(_ choices: [DropChoice]) {
        pendingDrop = nil
        isImporting = true
        Task { await place(choices) }
    }

    func cancelDrop() {
        pendingDrop = nil
    }

    private func place(_ choices: [DropChoice]) async {
        var problems: [String] = []
        var placing: [(DropChoice, SourceFolder)] = []
        var asked: Set<GameSystem> = []
        // A game whose emulator is turned off stays where it is, and the alert asks to turn the emulator on.
        var turnedOff: [Emulator: Set<GameSystem>] = [:]
        for choice in choices {
            let emulator = choice.match.emulator
                ?? choice.system.emulators.first(where: settings.isEnabled)
                ?? choice.system.emulator
            guard settings.isEnabled(emulator) else {
                turnedOff[emulator, default: []].insert(choice.system)
                continue
            }
            let enabledFolders = settings.folders.filter { settings.isEnabled($0.emulator) }
            var folder = DropImport.folder(for: choice.system, emulator: emulator, in: enabledFolders)
            if folder == nil, asked.insert(choice.system).inserted, let path = Self.chooseFolder(for: choice.system) {
                let added = SourceFolder(system: choice.system, path: PathList.normalize(path), emulator: emulator)
                settings.folders.append(added)
                persist()
                folder = added
            }
            guard let folder else {
                problems.append("\(choice.match.url.lastPathComponent) has no \(choice.system.title) folder.")
                continue
            }
            placing.append((choice, folder))
        }

        let outcomes = await Task.detached(priority: .userInitiated) {
            placing.map { choice, folder in
                DropImport.place(choice.match, system: choice.system, in: URL(fileURLWithPath: folder.path))
            }
        }.value
        var emulators: Set<Emulator> = []
        var added = 0
        var imported: [String] = []
        for ((choice, folder), outcome) in zip(placing, outcomes) {
            let name = choice.match.url.lastPathComponent
            switch outcome {
            case .placed(let boot):
                added += 1
                emulators.insert(folder.emulator)
                imported.append(boot.standardizedFileURL.path)
            case .alreadyThere:
                imported.append(choice.match.url.standardizedFileURL.path)
                emulators.insert(folder.emulator)
            case .taken(let existing):
                problems.append("\(existing) is already in the \(choice.system.title) folder.")
            case .failed(let reason):
                problems.append("\(name) couldn't be moved. \(reason)")
            }
        }
        isImporting = false
        if !emulators.isEmpty {
            update(keepingKnown: true, only: emulators.count == 1 ? emulators.first : nil, imported: imported)
        }
        for emulator in Emulator.allCases {
            guard let systems = turnedOff[emulator] else { continue }
            let names = GameSystem.allCases.filter(systems.contains).map(\.title).formatted(.list(type: .and))
            problems.append("Turn on \(emulator.displayName) in Settings to add \(names) games.")
        }
        if !problems.isEmpty {
            let title = added == 0 ? "No games added" : "Some games weren't added"
            dropReport = DropReport(title: title, message: problems.joined(separator: "\n"), offersSettings: !turnedOff.isEmpty)
        }
    }

    /// Asks where the games of a system with no folder go. The folder is added to Settings.
    private static func chooseFolder(for system: GameSystem) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder for \(system.title) games."
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    func folders(for system: GameSystem, emulator: Emulator) -> [SourceFolder] {
        settings.folders.filter { $0.system == system && $0.emulator == emulator }
    }

    func launchSelected() {
        guard let game = selectedGames.first else { return }
        launch(game)
    }

    func launch(ids: Set<Game.ID>) {
        let ordered = games.filter { ids.contains($0.id) }
        guard let game = ordered.first else { return }
        launch(game)
    }

    /// Quits the emulator from the last launch. The button stays Stop until that application or process exits.
    func stop() {
        guard isRunning else { return }
        stopAttempt += 1
        if let runningProcess {
            runningProcess.terminate()
            return
        }
        guard running != nil else { return }
        quitRunningEmulator(attempt: stopAttempt, remaining: 20)
    }

    func revealSelected() {
        reveal(ids: selection)
    }

    private func markPlayed(_ game: Game) {
        change(game.id) { $0.lastPlayed = Date() }
    }

    private static func loadLastPlayed() -> [String: Date] {
        UserDefaults.standard.dictionary(forKey: lastPlayedKey) as? [String: Date] ?? [:]
    }

    func setAppearance(_ appearance: Appearance) {
        self.appearance = appearance
        appearance.apply()
        UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
    }

    /// Light when the windows are dark, dark when they are light. From Automatic it starts from what macOS shows now.
    func switchAppearance() {
        let isDark = NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        setAppearance(isDark ? .light : .dark)
    }

    func setLaunchDisplay(_ display: LaunchDisplay) {
        launchDisplay = display
        UserDefaults.standard.set(display.stored, forKey: Self.displayKey)
    }

    /// Opens the emulator by itself, with no game and no change to its settings, as a double click in the Finder would.
    func openEmulator(_ emulator: Emulator) {
        guard let appPath = settings.appPath(for: emulator), !appPath.isEmpty,
              FileManager.default.fileExists(atPath: appPath)
        else {
            launchError = LaunchError.missingApp(emulator).errorDescription
            return
        }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: appPath), configuration: .init()) { _, error in
            guard let error else { return }
            Task { @MainActor in
                self.launchError = error.localizedDescription
            }
        }
    }

    func reveal(ids: Set<Game.ID>) {
        let urls = games.filter { ids.contains($0.id) }.map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    private var selectedGames: [Game] {
        games.filter { selection.contains($0.id) }
    }

    private func launch(_ game: Game) {
        guard !isRunning else { return }
        let appPath = settings.appPath(for: game.emulator)
        let screens = MonitorFrame.connected()
        let display = launchDisplay.resolved(screenCount: screens.count)
        let monitor = screens.first { $0.number == display.monitorNumber }
        runningGame = game
        stopAttempt += 1
        let attempt = stopAttempt
        launchAttempt = attempt
        Task {
            do {
                let launched = try await Task.detached(priority: .userInitiated) {
                    try Launcher.launch(appPath: appPath, game: game, display: display, monitor: monitor) { process, status in
                        Task { @MainActor in
                            self.processDidExit(process, status: status)
                        }
                    }
                }.value
                switch launched {
                case .process(let process):
                    markPlayed(game)
                    runningProcess = process
                    // Stop pressed while the process was starting.
                    if attempt != stopAttempt { process.terminate() }
                    // The process can end before this point, and its exit was then ignored.
                    if let status = process.exitStatus { processDidExit(process, status: status) }
                    return
                case .application(let launchedApp):
                    guard attempt == stopAttempt else {
                        await quit(launchedApp)
                        if running == nil { clearRunning() }
                        return
                    }
                    markPlayed(game)
                    running = launchedApp
                    await watchUntilRunning(attempt: attempt)
                }
            } catch {
                guard attempt == stopAttempt else {
                    clearRunning()
                    return
                }
                launchError = error.localizedDescription
                clearRunning()
            }
        }
    }

    private func quit(_ launched: LaunchedEmulator) async {
        for _ in 0..<20 {
            let apps = liveApplications(launched)
            if !apps.isEmpty {
                for app in apps { app.terminate() }
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    /// A command-line emulator ended. A non-zero status the user did not cause with Stop is shown as an alert.
    private func processDidExit(_ process: EmulatorProcess, status: Int32) {
        guard runningProcess === process else { return }
        let stopped = stopAttempt != launchAttempt
        if status != 0, !stopped {
            launchError = LaunchError.exited(process.emulator, status: status, output: process.output).errorDescription
        }
        clearRunning()
    }

    private func emulatorDidQuit(bundleIdentifier: String?, bundlePath: String?) {
        guard let running, running.matches(bundleIdentifier: bundleIdentifier, bundlePath: bundlePath) else { return }
        if liveApplications(running).isEmpty {
            clearRunning()
        }
    }

    private func quitRunningEmulator(attempt: Int, remaining: Int) {
        guard attempt == stopAttempt, let running else { return }
        let apps = liveApplications(running)
        if !apps.isEmpty {
            for app in apps {
                app.terminate()
            }
            return
        }
        guard remaining > 0 else {
            clearRunning()
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            quitRunningEmulator(attempt: attempt, remaining: remaining - 1)
        }
    }

    /// `open` can return before the application is listed, or the application can quit in that gap.
    private func watchUntilRunning(attempt: Int) async {
        for _ in 0..<20 {
            if attempt != stopAttempt { return }
            guard let running else { return }
            if !liveApplications(running).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(150))
        }
        guard attempt == stopAttempt else { return }
        clearRunning()
    }

    private func liveApplications(_ running: LaunchedEmulator) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            running.matches($0) && !$0.isTerminated && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
    }

    private func clearRunning() {
        running = nil
        runningProcess = nil
        runningGame = nil
    }

    private func persist() {
        // Nothing is saved before setup ends, so quitting in the middle of it shows it again.
        guard !needsSetup else { return }
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }

    private static func loadSaved() -> LibrarySettings? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(LibrarySettings.self, from: data)
    }

    private func countLabel(_ count: Int) -> String {
        count == 1 ? "1 game" : "\(count) games"
    }
}

/// How many of a sync's or a rebuild's covers have been looked for.
struct CoverProgress: Equatable {
    var done: Int
    var total: Int
}
