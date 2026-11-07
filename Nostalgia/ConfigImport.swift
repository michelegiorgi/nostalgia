import Foundation

enum Emulator: String, Codable, CaseIterable, Identifiable, Sendable {
    case duckstation
    case pcsx2
    case flycast
    case dolphin

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .duckstation: "DuckStation"
        case .pcsx2: "PCSX2"
        case .flycast: "Flycast"
        case .dolphin: "Dolphin"
        }
    }

    var appFileName: String {
        switch self {
        case .duckstation: "DuckStation.app"
        case .pcsx2: "PCSX2.app"
        case .flycast: "Flycast.app"
        case .dolphin: "Dolphin.app"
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
    case gamecube
    case wii

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playstation: "PlayStation"
        case .playstation2: "PlayStation 2"
        case .dreamcast: "Dreamcast"
        case .gamecube: "GameCube"
        case .wii: "Wii"
        }
    }

    var emulator: Emulator {
        switch self {
        case .playstation: .duckstation
        case .playstation2: .pcsx2
        case .dreamcast: .flycast
        case .gamecube, .wii: .dolphin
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
        case .gamecube, .wii:
            ["rvz", "iso", "gcm", "gcz", "wia", "wbfs", "wad", "ciso"]
        }
    }
}

struct Game: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    let title: String
    let system: GameSystem
    var details = GameDetails()
    /// When Nostalgia last started this game, kept across launches by `LibraryModel`.
    var lastPlayed: Date?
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

    func appPath(for emulator: Emulator) -> String? {
        appPaths[emulator.rawValue]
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

        var appPaths: [String: String] = [:]
        for emulator in Emulator.allCases {
            if let path = discover(emulator) {
                appPaths[emulator.rawValue] = path
            }
        }
        return LibrarySettings(appPaths: appPaths, folders: folders)
    }

    static func discover(_ emulator: Emulator) -> String? {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser
        let candidates = [
            "/Applications/\(emulator.appFileName)",
            home.appendingPathComponent("Applications").appendingPathComponent(emulator.appFileName).path,
        ]
        return candidates.first { fileManager.fileExists(atPath: $0) }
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
