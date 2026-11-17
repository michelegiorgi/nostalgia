import Foundation

enum Emulator: String, Codable, CaseIterable, Identifiable, Sendable {
    case duckstation
    case pcsx2
    case flycast
    case dolphin
    case mupen64plus
    case mesen
    case blastem
    case ymir
    case fbneo
    case mame

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .duckstation: "DuckStation"
        case .pcsx2: "PCSX2"
        case .flycast: "Flycast"
        case .dolphin: "Dolphin"
        case .mupen64plus: "Mupen64Plus"
        case .fbneo: "FinalBurn Neo"
        case .mesen: "Mesen"
        case .blastem: "BlastEm"
        case .ymir: "Ymir"
        case .mame: "MAME"
        }
    }

    /// A command-line emulator is an executable with no app bundle around it.
    var isCommandLine: Bool {
        switch self {
        case .duckstation, .pcsx2, .flycast, .dolphin, .mesen, .ymir: false
        case .mupen64plus, .fbneo, .blastem, .mame: true
        }
    }

    /// The emulator's own configuration can name game folders. Mupen64Plus and Ymir have no such setting.
    var keepsGameFolders: Bool {
        switch self {
        case .duckstation, .pcsx2, .flycast, .dolphin, .mesen, .blastem, .fbneo, .mame: true
        case .mupen64plus, .ymir: false
        }
    }

    /// Nostalgia starts the emulator as its own child process instead of handing the game to `open`.
    /// Every command-line emulator runs this way, and so do Mesen and Ymir, applications whose bundle executable
    /// Nostalgia runs directly so that Stop and the exit status follow that process.
    var runsAsChildProcess: Bool {
        switch self {
        case .duckstation, .pcsx2, .flycast, .dolphin: false
        case .mupen64plus, .fbneo, .mesen, .blastem, .ymir, .mame: true
        }
    }

    /// Where the emulator is looked for when nothing was chosen in Settings.
    var defaultLocations: [String] {
        switch self {
        case .duckstation, .pcsx2, .flycast, .dolphin, .mesen, .ymir:
            let name = "\(displayName).app"
            let home = FileManager.default.homeDirectoryForCurrentUser
            return ["/Applications/\(name)", home.appending(path: "Applications/\(name)").path]
        case .mupen64plus:
            return ["/opt/homebrew/bin/mupen64plus", "/usr/local/bin/mupen64plus"]
        case .fbneo:
            // Built from source; see docs/adr/0010-command-line-emulators.md.
            let home = FileManager.default.homeDirectoryForCurrentUser
            return [home.appending(path: ".local/bin/fbneo").path, "/opt/homebrew/bin/fbneo", "/usr/local/bin/fbneo"]
        case .blastem:
            // The local build picks the monitor for full screen; Homebrew's opens on the main display.
            let home = FileManager.default.homeDirectoryForCurrentUser
            return [home.appending(path: ".local/bin/blastem").path, "/opt/homebrew/bin/blastem", "/usr/local/bin/blastem"]
        case .mame:
            return ["/opt/homebrew/bin/mame", "/usr/local/bin/mame"]
        }
    }

    var systems: [GameSystem] {
        GameSystem.allCases.filter { $0.emulators.contains(self) }
    }
}

enum GameSystem: String, Codable, CaseIterable, Identifiable, Sendable {
    case playstation
    case playstation2
    case dreamcast
    case nintendo64
    case gamecube
    case wii
    case nes
    case snes
    case masterSystem
    case megaDrive
    case saturn
    case arcade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playstation: "PlayStation"
        case .playstation2: "PlayStation 2"
        case .dreamcast: "Dreamcast"
        case .nintendo64: "Nintendo 64"
        case .gamecube: "GameCube"
        case .wii: "Wii"
        case .arcade: "Arcade"
        case .nes: "NES"
        case .snes: "SNES"
        case .masterSystem: "Master System"
        case .megaDrive: "Mega Drive"
        case .saturn: "Saturn"
        }
    }

    /// The emulator a folder of this system gets when nothing else is said. Arcade's is FinalBurn Neo.
    var emulator: Emulator {
        switch self {
        case .playstation: .duckstation
        case .playstation2: .pcsx2
        case .dreamcast: .flycast
        case .nintendo64: .mupen64plus
        case .gamecube, .wii: .dolphin
        case .arcade: .fbneo
        case .nes, .snes, .masterSystem: .mesen
        case .megaDrive: .blastem
        case .saturn: .ymir
        }
    }

    /// Every emulator that runs this system. Arcade has FinalBurn Neo and MAME, each with its own folders;
    /// every set MAME runs is an Arcade game, whatever the machine.
    var emulators: [Emulator] {
        self == .arcade ? [.fbneo, .mame] : [emulator]
    }

    var bootExtensions: Set<String> {
        switch self {
        case .playstation:
            ["cue", "chd", "pbp", "m3u", "iso"]
        case .playstation2:
            ["iso", "chd", "cso", "zso", "gz", "mdf", "nrg", "cue"]
        case .dreamcast:
            ["gdi", "cdi", "chd", "cue"]
        case .nintendo64:
            ["z64", "n64", "v64"]
        case .gamecube, .wii:
            ["rvz", "iso", "gcm", "gcz", "wia", "wbfs", "wad", "ciso"]
        case .arcade:
            ["zip", "7z"]
        case .nes:
            ["nes"]
        case .snes:
            ["sfc", "smc"]
        case .masterSystem:
            ["sms"]
        case .megaDrive:
            ["md", "bin", "gen", "smd"]
        case .saturn:
            // The cue names the data track and the audio tracks beside it, so those are not listed on their own.
            ["cue", "chd", "ccd", "mds"]
        }
    }
}

/// One game as the library keeps it in `LibraryStore`. The title, the details, and the cover come from the last
/// rebuild or sync, or from the user's edits in the inspector.
struct Game: Identifiable, Hashable, Sendable, Codable {
    var id: String { path }
    let path: String
    var title: String
    let system: GameSystem
    /// The emulator that starts the game: the one whose folder it was found in.
    let emulator: Emulator
    var details = GameDetails()
    /// When Nostalgia last started this game.
    var lastPlayed: Date?
    /// The catalog's full name when the title shortens it, as for an arcade set. Covers are named after it.
    var fullTitle: String?
    /// The image file of the cover, or nil when no source had one.
    var cover: String?
    var year: Int? { details.year }

    var url: URL { URL(fileURLWithPath: path) }
    var format: String { url.pathExtension.uppercased() }
    var fileName: String { url.lastPathComponent }
    var systemTitle: String { system.title }
    var yearText: String { year.map(String.init) ?? "" }
    var developerText: String { details.developer ?? "" }
    var publisherText: String { details.publisher ?? "" }
    var genreText: String { details.genre ?? "" }
    var emulatorText: String { emulator.displayName }
    /// Never played sorts as the oldest.
    var lastPlayedOrder: Date { lastPlayed ?? .distantPast }
    var lastPlayedText: String { lastPlayed.map(Self.playedText) ?? "Never" }
    var coverTitle: String { fullTitle ?? title }

    /// "2 hours ago", "yesterday", "last week".
    static func playedText(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named))
    }
}

extension Game {
    init(path: String, title: String, system: GameSystem, emulator: Emulator? = nil) {
        self.path = path
        self.title = title
        self.system = system
        self.emulator = emulator ?? system.emulator
    }

    /// A library saved before a system could have more than one emulator has the system's emulator for every game.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        title = try container.decode(String.self, forKey: .title)
        system = try container.decode(GameSystem.self, forKey: .system)
        emulator = try container.decodeIfPresent(Emulator.self, forKey: .emulator) ?? system.emulator
        details = try container.decodeIfPresent(GameDetails.self, forKey: .details) ?? GameDetails()
        lastPlayed = try container.decodeIfPresent(Date.self, forKey: .lastPlayed)
        fullTitle = try container.decodeIfPresent(String.self, forKey: .fullTitle)
        cover = try container.decodeIfPresent(String.self, forKey: .cover)
    }
}

/// A folder of games for one system, scanned for one emulator. Arcade has folders for FinalBurn Neo and for MAME.
struct SourceFolder: Codable, Hashable, Identifiable, Sendable {
    var system: GameSystem
    var path: String
    var emulator: Emulator

    var id: String { "\(emulator.rawValue)\n\(system.rawValue)\n\(path)" }

    init(system: GameSystem, path: String, emulator: Emulator? = nil) {
        self.system = system
        self.path = path
        self.emulator = emulator ?? system.emulator
    }

    /// Settings saved before a system could have more than one emulator have the system's emulator for every folder.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        system = try container.decode(GameSystem.self, forKey: .system)
        path = try container.decode(String.self, forKey: .path)
        emulator = try container.decodeIfPresent(Emulator.self, forKey: .emulator) ?? system.emulator
    }
}

struct LibrarySettings: Codable, Equatable, Sendable {
    var appPaths: [String: String]
    var folders: [SourceFolder]
    /// Emulators turned off in Settings. Their games stay in the library and are hidden with their systems.
    var disabledEmulators: Set<Emulator> = []

    func appPath(for emulator: Emulator) -> String? {
        appPaths[emulator.rawValue]
    }

    func isEnabled(_ emulator: Emulator) -> Bool {
        !disabledEmulators.contains(emulator)
    }
}

extension LibrarySettings {
    /// Settings saved before emulators could be turned off have every emulator on.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        appPaths = try container.decode([String: String].self, forKey: .appPaths)
        folders = try container.decode([SourceFolder].self, forKey: .folders)
        disabledEmulators = try container.decodeIfPresent(Set<Emulator>.self, forKey: .disabledEmulators) ?? []
    }
}

enum PathList {
    static func split(_ raw: String) -> [String] {
        raw
            .split(whereSeparator: { $0 == "|" || $0 == ";" || $0 == "\n" || $0 == "\r" })
            .map { normalize(String($0)) }
            .filter { !$0.isEmpty }
    }

    static func normalize(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }
}

struct INIFile {
    var sections: [String: [String: [String]]] = [:]

    static func parse(_ text: String) -> INIFile {
        var file = INIFile()
        var section = ""
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                section = String(line[line.index(after: line.startIndex)..<end])
                    .trimmingCharacters(in: .whitespaces)
                    .lowercased()
                continue
            }
            guard let separator = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<separator]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            file.sections[section, default: [:]][key, default: []].append(value)
        }
        return file
    }

    func values(section: String, key: String) -> [String] {
        guard let keys = sections[section.lowercased()] else { return [] }
        if let exact = keys[key] { return exact }
        return keys.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value ?? []
    }

    func values(key: String) -> [String] {
        sections.values.flatMap { values in
            if let exact = values[key] { return exact }
            return values.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value ?? []
        }
    }
}

enum ConfigImport {
    static func load() -> LibrarySettings {
        var folders: [SourceFolder] = []

        func add(_ system: GameSystem, paths: [String], emulator: Emulator? = nil) {
            for path in paths where !path.isEmpty {
                let folder = SourceFolder(system: system, path: path, emulator: emulator)
                if !folders.contains(folder) {
                    folders.append(folder)
                }
            }
        }

        let home = FileManager.default.homeDirectoryForCurrentUser
        if let text = read(home.appending(path: "Library/Application Support/DuckStation/settings.ini")) {
            let ini = INIFile.parse(text)
            add(.playstation, paths: ini.values(section: "GameList", key: "RecursivePaths").flatMap(PathList.split))
        }
        if let text = read(home.appending(path: "Library/Application Support/PCSX2/inis/PCSX2.ini")) {
            let ini = INIFile.parse(text)
            add(.playstation2, paths: ini.values(section: "GameList", key: "Paths").flatMap(PathList.split))
        }
        if let text = read(home.appending(path: "Library/Application Support/Flycast/emu.cfg")) {
            let ini = INIFile.parse(text)
            add(.dreamcast, paths: ini.values(key: "Dreamcast.ContentPath").flatMap(PathList.split))
        }
        if let text = read(home.appending(path: "Library/Application Support/Dolphin/Config/Dolphin.ini")) {
            let ini = INIFile.parse(text)
            let general = ini.sections["general"] ?? [:]
            let isoPaths = general.keys
                .filter { $0.range(of: #"^ISOPath[0-9]+$"#, options: .regularExpression) != nil }
                .sorted()
                .flatMap { general[$0] ?? [] }
                .flatMap(PathList.split)
            add(.gamecube, paths: isoPaths)
            for path in isoPaths {
                if let wii = wiiFolder(beside: path) {
                    add(.wii, paths: [wii])
                }
            }
        }

        if let text = read(home.appending(path: "Library/Application Support/fbneo/config/fbneo.ini")) {
            add(.arcade, paths: fbneoRomPaths(text))
        }
        if let mame = discover(.mame) {
            add(.arcade, paths: mameRomPaths(executable: mame), emulator: .mame)
        }

        // Mesen's game folder counts only when its own default is overridden. Mupen64Plus and Ymir keep no game folder.
        if let text = read(home.appending(path: "Library/Application Support/Mesen2/settings.json")) {
            let paths = mesenGameFolder(text).map { [$0] } ?? []
            for system in [GameSystem.nes, .snes, .masterSystem] {
                add(system, paths: paths, emulator: .mesen)
            }
        }
        if let text = read(home.appending(path: ".config/blastem/blastem.cfg")) {
            add(.megaDrive, paths: blastemInitialPath(text, home: home.path).map { [$0] } ?? [], emulator: .blastem)
        }

        var appPaths: [String: String] = [:]
        for emulator in Emulator.allCases {
            if let path = discover(emulator) {
                appPaths[emulator.rawValue] = path
            }
        }
        return LibrarySettings(appPaths: appPaths, folders: folders)
    }

    /// FinalBurn Neo writes `szAppRomPaths[0]` to `szAppRomPaths[19]` as "key value" lines, not "key = value".
    /// Its relative default `roms/` and the default `/usr/local/share/roms/` are left out unless the folder exists.
    static func fbneoRomPaths(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            guard line.hasPrefix("szAppRomPaths[") else { return nil }
            guard let space = line.firstIndex(of: " ") else { return nil }
            let path = String(line[line.index(after: space)...]).trimmingCharacters(in: .whitespaces)
            guard path.hasPrefix("/") else { return nil }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
                return nil
            }
            return PathList.normalize(path)
        }
    }

    /// Mesen's `Preferences.GameFolder`, when `OverrideGameFolder` is on and the folder exists.
    /// The file starts with a byte order mark.
    static func mesenGameFolder(_ text: String) -> String? {
        let json = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let preferences = root["Preferences"] as? [String: Any],
              preferences["OverrideGameFolder"] as? Bool == true,
              let path = preferences["GameFolder"] as? String
        else { return nil }
        return existingFolder(path)
    }

    /// BlastEm's `initial_path` in the `ui` block, where its ROM browser starts. The default `$HOME` is the whole home
    /// folder, not a game folder, so it is left out, and so is `$EXEDIR`.
    static func blastemInitialPath(_ text: String, home: String) -> String? {
        guard let line = text.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { $0.hasPrefix("initial_path ") || $0.hasPrefix("initial_path\t") })
        else { return nil }
        var path = line.dropFirst("initial_path".count).trimmingCharacters(in: .whitespaces)
        if path.contains("$EXEDIR") { return nil }
        if path.hasPrefix("$HOME") { path = home + path.dropFirst("$HOME".count) }
        guard let folder = existingFolder(path), folder != PathList.normalize(home) else { return nil }
        return folder
    }

    private static func existingFolder(_ path: String) -> String? {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }
        return PathList.normalize(expanded)
    }

    /// MAME's own `rompath`, as `-showconfig` resolves it from every mame.ini it reads. Paths are separated by
    /// semicolons and can start with `$HOME` or `~`. A relative path, such as the default `roms`, depends on the folder
    /// MAME starts in and is left out, and so is a folder that does not exist.
    static func mameRomPaths(executable: String) -> [String] {
        guard let output = run(executable, ["-showconfig"]) else { return [] }
        return mameRomPaths(showconfig: output)
    }

    static func mameRomPaths(showconfig output: String) -> [String] {
        guard let line = output.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("rompath ") }) else { return [] }
        var value = line.dropFirst("rompath".count).trimmingCharacters(in: .whitespaces)
        if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
            value = String(value.dropFirst().dropLast())
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return value.split(separator: ";").compactMap { part -> String? in
            var path = part.trimmingCharacters(in: .whitespaces)
            if path.hasPrefix("$HOME") { path = home + path.dropFirst("$HOME".count) }
            path = (path as NSString).expandingTildeInPath
            guard path.hasPrefix("/") else { return nil }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
                return nil
            }
            return PathList.normalize(path)
        }
    }

    /// The standard output of a program that prints and exits, or nil when it fails. With `anyStatus`, the output
    /// counts whatever the exit status: MAME ends with 5 when one of the sets it was asked about is unknown.
    static func run(_ executable: String, _ arguments: [String], anyStatus: Bool = false) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        do { try process.run() } catch { return nil }
        // Read before waiting: a full pipe would stall the program.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard anyStatus || process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func discover(_ emulator: Emulator) -> String? {
        emulator.defaultLocations.first { FileManager.default.fileExists(atPath: $0) }
    }

    private static func wiiFolder(beside gamecubePath: String) -> String? {
        let gamecube = URL(fileURLWithPath: gamecubePath)
        guard gamecube.lastPathComponent.caseInsensitiveCompare("GameCube") == .orderedSame else { return nil }
        let wii = gamecube.deletingLastPathComponent().appendingPathComponent("Wii")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: wii.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }
        return wii.path
    }

    private static func read(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }
}
