import AppKit
import Observation

@MainActor
@Observable
final class LibraryModel {
    private static let defaultsKey = "nostalgia.librarySettings"
    private static let displayKey = "nostalgia.launchDisplay"
    private static let lastPlayedKey = "nostalgia.lastPlayed"

    private(set) var games: [Game] = []
    private(set) var settings: LibrarySettings
    var query = ""
    var systemFilter: GameSystem?
    var selection: Set<Game.ID> = []
    private(set) var isScanning = false
    var launchError: String?
    var launchDisplay: LaunchDisplay
    var focusSearch: () -> Void = {}
    private(set) var isRunning = false

    private var scanGeneration = UUID()
    private var running: LaunchedEmulator?
    private var runningProcess: EmulatorProcess?
    private var stopAttempt = 0
    /// The value of `stopAttempt` when the current game started. Stop moves `stopAttempt` past it.
    private var launchAttempt = 0
    private var terminationObserver: NSObjectProtocol?

    init() {
        launchDisplay = LaunchDisplay(stored: UserDefaults.standard.string(forKey: Self.displayKey))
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
            persist()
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
        reload()
    }

    isolated deinit {
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
        }
    }

    var filteredGames: [Game] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return games.filter { game in
            if let systemFilter, game.system != systemFilter { return false }
            if needle.isEmpty { return true }
            return game.title.localizedStandardContains(needle) || game.fileName.localizedStandardContains(needle)
        }
    }

    var statusText: String {
        if isScanning { return "Scanning…" }
        let shown = filteredGames.count
        let total = games.count
        if shown == total {
            return countLabel(total)
        }
        return "\(shown) of \(countLabel(total))"
    }

    func reload() {
        let folders = settings.folders
        let generation = UUID()
        scanGeneration = generation
        isScanning = true
        Task {
            let scanned = await Task.detached(priority: .userInitiated) {
                Scanner.scan(folders: folders)
            }.value
            guard scanGeneration == generation else { return }
            let played = Self.loadLastPlayed()
            games = scanned.map { game in
                var known = game
                known.lastPlayed = played[game.path]
                return known
            }
            selection = selection.filter { id in scanned.contains { $0.id == id } }
            isScanning = false
            await loadDetails(scanned, generation: generation)
        }
    }

    /// Fills in the details from local sources and the cached snapshot first, then from the network.
    private func loadDetails(_ scanned: [Game], generation: UUID) async {
        let duckStation = settings.appPath(for: .duckstation)
        for allowNetwork in [false, true] {
            let found = await Task.detached(priority: .utility) {
                await GameDetailsLookup.lookup(scanned, duckStationApp: duckStation, allowNetwork: allowNetwork)
            }.value
            guard scanGeneration == generation else { return }
            let changed = games.contains { game in found[game.id].map { $0 != game.details } ?? false }
            guard changed else { continue }
            games = games.map { game in
                var detailed = game
                detailed.details = found[game.id] ?? game.details
                return detailed
            }
        }
    }

    func reimport() {
        let fresh = ConfigImport.load()
        var appPaths = fresh.appPaths
        for emulator in Emulator.allCases where appPaths[emulator.rawValue] == nil {
            if let existing = settings.appPaths[emulator.rawValue] {
                appPaths[emulator.rawValue] = existing
            }
        }
        settings = LibrarySettings(appPaths: appPaths, folders: fresh.folders)
        persist()
        reload()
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

    func addFolder(system: GameSystem, path: String) {
        let folder = SourceFolder(system: system, path: PathList.normalize(path))
        guard !folder.path.isEmpty, !settings.folders.contains(folder) else { return }
        settings.folders.append(folder)
        persist()
        reload()
    }

    func removeFolder(_ folder: SourceFolder) {
        settings.folders.removeAll { $0 == folder }
        persist()
        reload()
    }

    func folders(for system: GameSystem) -> [SourceFolder] {
        settings.folders.filter { $0.system == system }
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

    /// The date of the last launch of each game, by file path, saved in the app's defaults.
    private func markPlayed(_ game: Game) {
        let now = Date()
        var played = Self.loadLastPlayed()
        played[game.path] = now
        UserDefaults.standard.set(played, forKey: Self.lastPlayedKey)
        if let index = games.firstIndex(where: { $0.id == game.id }) {
            games[index].lastPlayed = now
        }
    }

    private static func loadLastPlayed() -> [String: Date] {
        UserDefaults.standard.dictionary(forKey: lastPlayedKey) as? [String: Date] ?? [:]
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
            Task { @MainActor [weak self] in
                self?.launchError = error.localizedDescription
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
        let appPath = settings.appPath(for: game.system.emulator)
        let screens = MonitorFrame.connected()
        let display = launchDisplay.resolved(screenCount: screens.count)
        let monitor = screens.first { $0.number == display.monitorNumber }
        isRunning = true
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
        isRunning = false
    }

    private func persist() {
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
