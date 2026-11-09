import Foundation

enum Emulator: String, Codable, CaseIterable, Identifiable, Sendable {
    case duckstation
    case pcsx2
    case flycast
    case dolphin
    case mupen64plus
    case fbneo
    case mesen
    case blastem
    case ymir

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
        }
    }

    /// A command-line emulator is an executable with no app bundle around it.
    var isCommandLine: Bool {
        switch self {
        case .duckstation, .pcsx2, .flycast, .dolphin, .mesen, .ymir: false
        case .mupen64plus, .fbneo, .blastem: true
        }
    }

    /// Nostalgia starts the emulator as its own child process instead of handing the game to `open`.
    /// Every command-line emulator runs this way, and so do Mesen and Ymir, applications whose bundle executable
    /// Nostalgia runs directly so that Stop and the exit status follow that process.
    var runsAsChildProcess: Bool {
        switch self {
        case .duckstation, .pcsx2, .flycast, .dolphin: false
        case .mupen64plus, .fbneo, .mesen, .blastem, .ymir: true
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
        }
    }

    var systems: [GameSystem] {
        GameSystem.allCases.filter { $0.emulator == self }
    }
}

enum GameSystem: String, Codable, CaseIterable, Identifiable, Sendable {
    case playstation
    case playstation2
    case dreamcast
    case nintendo64
    case gamecube
    case wii
    case arcade
    case nes
    case snes
    case masterSystem
    case megaDrive
    case saturn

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

    /// The folder OpenEmu kept the system's games in, for an emulator that keeps no game folder of its own.
    var openEmuFolder: String? {
        switch self {
        case .nintendo64: "Nintendo 64"
        case .nes: "Nintendo (NES)"
        case .snes: "Super Nintendo (SNES)"
        case .masterSystem: "Sega Master System"
        case .megaDrive: "Sega Mega Drive"
        case .saturn: "Sega Saturn"
        case .playstation, .playstation2, .dreamcast, .gamecube, .wii, .arcade: nil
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
    var emulatorText: String { system.emulator.displayName }
    /// Never played sorts as the oldest.
    var lastPlayedOrder: Date { lastPlayed ?? .distantPast }
    var lastPlayedText: String { lastPlayed.map(Self.playedText) ?? "Never" }
    var coverTitle: String { fullTitle ?? title }

    /// "2 hours ago", "yesterday", "last week".
    static func playedText(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named))
    }
}

struct SourceFolder: Codable, Hashable, Identifiable, Sendable {
    var system: GameSystem
    var path: String

    var id: String { "\(system.rawValue)\n\(path)" }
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

        func add(_ system: GameSystem, paths: [String]) {
            for path in paths where !path.isEmpty {
                let folder = SourceFolder(system: system, path: path)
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

        // Mupen64Plus, Mesen, BlastEm, and Ymir keep no game folder. Their games start in the folders OpenEmu used for them.
        let openEmuRoms = home.appending(path: "Library/Application Support/OpenEmu/Game Library/roms")
        for system in GameSystem.allCases {
            guard let name = system.openEmuFolder else { continue }
            let folder = openEmuRoms.appending(path: name)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue {
                add(system, paths: [folder.path])
            }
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
