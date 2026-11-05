import AppKit
import Observation

@MainActor
@Observable
final class LibraryModel {
    private static let defaultsKey = "nostalgia.librarySettings"
    private static let displayKey = "nostalgia.launchDisplay"

    private(set) var games: [Game] = []
    private(set) var settings: LibrarySettings
    var query = ""
    var systemFilter: GameSystem?
    var selection: Set<Game.ID> = []
    private(set) var isScanning = false
    var launchError: String?
    var launchDisplay: LaunchDisplay
    var focusSearch: () -> Void = {}

    private var scanGeneration = UUID()

    init() {
        launchDisplay = LaunchDisplay(stored: UserDefaults.standard.string(forKey: Self.displayKey))
        if let saved = Self.loadSaved() {
            settings = saved
        } else {
            settings = ConfigImport.load()
            persist()
        }
        reload()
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
            games = scanned
            selection = selection.filter { id in scanned.contains { $0.id == id } }
            isScanning = false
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

    func revealSelected() {
        reveal(ids: selection)
    }

    func setLaunchDisplay(_ display: LaunchDisplay) {
        launchDisplay = display
        UserDefaults.standard.set(display.stored, forKey: Self.displayKey)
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
        let appPath = settings.appPath(for: game.system.emulator)
        let screens = MonitorFrame.connected()
        let display = launchDisplay.resolved(screenCount: screens.count)
        let monitor = screens.first { $0.number == display.monitorNumber }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try Launcher.launch(appPath: appPath, game: game, display: display, monitor: monitor)
                }.value
            } catch {
                launchError = error.localizedDescription
            }
        }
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
