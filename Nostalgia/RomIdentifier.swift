import Foundation

/// What a file dropped on Nostalgia is: the system it runs on and the files that go with it.
/// `systems` holds one system when the file says which, and more when it could be any of them;
/// see docs/adr/0015-drop-import.md.
struct RomMatch: Equatable, Sendable {
    /// The boot file.
    var url: URL
    /// The systems the boot file can be, in the order of the system filter. One when it is sure.
    var systems: [GameSystem]
    /// For Arcade, the emulator whose game list knows the set; nil when neither list does.
    var emulator: Emulator?
    /// The boot file first, then the tracks, discs, and images it names that sit beside it.
    var files: [URL]

    var isSure: Bool { systems.count == 1 }
}

enum RomIdentifier {
    /// Every boot file among the dropped files and the folders' contents, each with its tracks.
    /// A file that another boot file names, such as a cue's track or an m3u's disc, is not a game of its own.
    /// `mameApp` is asked for the arcade sets FinalBurn Neo's list does not know.
    static func identify(
        dropped urls: [URL],
        arcade: [String: ArcadeSet] = ArcadeList.shared,
        mameApp: String? = nil
    ) -> [RomMatch] {
        let files = urls.flatMap(expand)
        let archives = files.filter { ["zip", "7z"].contains($0.pathExtension.lowercased()) }
        let unknown = archives.map { $0.deletingPathExtension().lastPathComponent }.filter { arcade[$0] == nil }
        let mame = unknown.isEmpty ? [:] : MameList.sets(unknown, executable: mameApp)

        let matches = files.compactMap { identify($0, arcade: arcade, mame: mame) }
        var claimed: Set<URL> = []
        for match in matches {
            claimed.formUnion(match.files.dropFirst().map(\.standardizedFileURL))
        }
        var seen: Set<URL> = []
        return matches.filter {
            let url = $0.url.standardizedFileURL
            return !claimed.contains(url) && seen.insert(url).inserted
        }
    }

    /// The match for one file, or nil when it is not a boot file of any system: a track, a zipped console game,
    /// a cartridge without its header, or a file with another extension.
    static func identify(
        _ url: URL,
        arcade: [String: ArcadeSet] = [:],
        mame: [String: ArcadeSet] = [:]
    ) -> RomMatch? {
        let ext = url.pathExtension.lowercased()
        func sure(_ system: GameSystem, files: [URL] = []) -> RomMatch {
            RomMatch(url: url, systems: [system], files: [url] + files)
        }
        switch ext {
        case "z64", "n64", "v64": return sure(.nintendo64)
        case "nes": return sure(.nes)
        case "sfc", "smc": return sure(.snes)
        case "sms": return sure(.masterSystem)
        case "md", "gen", "smd": return sure(.megaDrive)
        case "pbp": return sure(.playstation)
        case "cdi": return sure(.dreamcast)
        case "gdi": return sure(.dreamcast, files: GDI.tracks(url))
        case "ccd": return sure(.saturn, files: siblings(of: url, extensions: ["img", "sub"]))
        case "mds": return sure(.saturn, files: siblings(of: url, extensions: ["mdf"]))
        case "wbfs", "wad": return sure(.wii)
        case "bin":
            // A cartridge says SEGA in its header; a disc track starts with a sector's sync bytes and goes with its cue.
            guard let header = read(url, at: 0x100, count: 16), String(decoding: header, as: UTF8.self).contains("SEGA")
            else { return nil }
            return sure(.megaDrive)
        case "zip", "7z":
            return arcadeMatch(url, arcade: arcade, mame: mame)
        case "m3u":
            return playlistMatch(url, arcade: arcade, mame: mame)
        case "cue":
            let sheet = Cue(url)
            let tracks = sheet.files
            let systems = sheet.dataTrack.map(Disc.systems) ?? []
            return RomMatch(url: url, systems: systems.isEmpty ? [.playstation, .playstation2, .dreamcast, .saturn] : systems, files: [url] + tracks)
        case "iso":
            let systems = Disc.systems(url)
            return RomMatch(url: url, systems: systems.isEmpty ? [.playstation, .playstation2, .gamecube, .wii] : systems, files: [url])
        case "gcm", "gcz", "ciso", "wia", "rvz":
            let systems = Dolphin.systems(url)
            return RomMatch(url: url, systems: systems.isEmpty ? [.gamecube, .wii] : systems, files: [url])
        case "chd":
            return RomMatch(url: url, systems: CHD.systems(url), files: [url])
        case "cso", "zso", "gz", "mdf", "nrg":
            // Formats only PCSX2 lists. An mdf beside an mds belongs to the mds.
            return RomMatch(url: url, systems: [.playstation2], files: [url])
        default:
            return nil
        }
    }

    // MARK: - Arcade

    /// A set is Arcade, for the emulator whose list knows it. An archive that holds one console game is not a set.
    private static func arcadeMatch(_ url: URL, arcade: [String: ArcadeSet], mame: [String: ArcadeSet]) -> RomMatch? {
        let name = url.deletingPathExtension().lastPathComponent
        let emulator: Emulator? = arcade[name] != nil ? .fbneo : mame[name] != nil ? .mame : nil
        if emulator == nil, url.pathExtension.lowercased() == "zip" {
            let console: Set = ["nes", "sfc", "smc", "sms", "md", "gen", "smd", "z64", "n64", "v64", "iso", "cue", "chd", "gdi", "cdi", "rvz"]
            let entries = Zip.entries(url)
            if entries.contains(where: { console.contains(($0 as NSString).pathExtension.lowercased()) }) { return nil }
        }
        return RomMatch(url: url, systems: [.arcade], emulator: emulator, files: [url])
    }

    /// An m3u lists the discs of one PlayStation game; each disc brings its own tracks.
    private static func playlistMatch(_ url: URL, arcade: [String: ArcadeSet], mame: [String: ArcadeSet]) -> RomMatch? {
        guard let text = readText(url) else { return nil }
        let directory = url.deletingLastPathComponent()
        let discs = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { directory.appending(path: $0).standardizedFileURL }
            .compactMap { identify($0, arcade: arcade, mame: mame) }
        guard let first = discs.first, first.systems.contains(.playstation) else { return nil }
        return RomMatch(url: url, systems: [.playstation], files: [url] + discs.flatMap(\.files))
    }

    // MARK: - Files

    /// A folder's files, hidden ones left out; a file as it is.
    private static func expand(_ url: URL) -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }
        guard isDirectory.boolValue else { return [url] }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        return enumerator.compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func siblings(of url: URL, extensions: [String]) -> [URL] {
        let stem = url.deletingPathExtension()
        return extensions.map { stem.appendingPathExtension($0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func read(_ url: URL, at offset: UInt64, count: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.read(upToCount: count), data.count == count
        else { return nil }
        return data
    }

    static func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), data.count < 1 << 20 else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }
}

// MARK: - Cue sheets and GDI

/// A cue names its tracks with FILE lines; the first file holding a data track is the one that says the system.
private struct Cue {
    var files: [URL] = []
    var dataTrack: URL?

    init(_ url: URL) {
        guard let text = RomIdentifier.readText(url) else { return }
        let directory = url.deletingLastPathComponent()
        var current: URL?
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let upper = trimmed.uppercased()
            if upper.hasPrefix("FILE") {
                let rest = trimmed.dropFirst(4).trimmingCharacters(in: .whitespaces)
                var name: String
                if rest.hasPrefix("\"") {
                    let quoted = rest.dropFirst()
                    name = String(quoted[..<(quoted.firstIndex(of: "\"") ?? quoted.endIndex)])
                } else {
                    name = String(rest.split(separator: " ").first ?? "")
                }
                name = name.replacingOccurrences(of: "\\", with: "/")
                current = nil
                guard !name.isEmpty else { continue }
                let file = directory.appending(path: name).standardizedFileURL
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                current = file
                if !files.contains(file) { files.append(file) }
            } else if upper.hasPrefix("TRACK"), !upper.contains("AUDIO"), dataTrack == nil, let current {
                dataTrack = current
            }
        }
    }
}

/// A GDI lists one track a line: number, start sector, type, sector size, file name, offset.
private enum GDI {
    static func tracks(_ url: URL) -> [URL] {
        guard let text = RomIdentifier.readText(url) else { return [] }
        let directory = url.deletingLastPathComponent()
        return text.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let name: String
            if let open = line.firstIndex(of: "\""), let close = line[line.index(after: open)...].firstIndex(of: "\"") {
                name = String(line[line.index(after: open)..<close])
            } else {
                let fields = line.split(separator: " ", omittingEmptySubsequences: true)
                guard fields.count >= 5 else { return nil }
                name = String(fields[4])
            }
            let file = directory.appending(path: name).standardizedFileURL
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
    }
}

// MARK: - Discs

/// A disc image read sector by sector: 2048 bytes a sector, or raw 2352-byte sectors whose sync bytes
/// and mode say where the 2048 bytes of data start.
private struct Disc {
    let url: URL
    let sectorSize: UInt64
    let dataOffset: UInt64

    init?(_ url: URL) {
        guard let head = RomIdentifier.read(url, at: 0, count: 16) else { return nil }
        self.url = url
        let sync = Data([0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00])
        if head.prefix(12) == sync {
            sectorSize = 2352
            dataOffset = head[15] == 2 ? 24 : 16
        } else {
            sectorSize = 2048
            dataOffset = 0
        }
    }

    func sector(_ number: UInt64, count: Int = 2048) -> Data? {
        RomIdentifier.read(url, at: number * sectorSize + dataOffset, count: count)
    }

    /// Saturn and Dreamcast discs start with SEGA's system area. A PlayStation disc is ISO 9660 with a SYSTEM.CNF
    /// whose BOOT2 line is a PlayStation 2 game and whose BOOT line is a PlayStation game. A GameCube or Wii disc
    /// carries Dolphin's magic words.
    static func systems(_ url: URL) -> [GameSystem] {
        let dolphin = Dolphin.systems(header: RomIdentifier.read(url, at: 0, count: 0x20))
        if !dolphin.isEmpty { return dolphin }
        guard let disc = Disc(url), let first = disc.sector(0, count: 16) else { return [] }
        let area = String(decoding: first, as: UTF8.self)
        if area.hasPrefix("SEGA SEGASATURN") { return [.saturn] }
        if area.hasPrefix("SEGA SEGAKATANA") { return [.dreamcast] }
        guard let config = disc.file(named: "SYSTEM.CNF") else { return [] }
        let text = String(decoding: config, as: UTF8.self).uppercased()
        if text.contains("BOOT2") { return [.playstation2] }
        if text.contains("BOOT") { return [.playstation] }
        return []
    }

    /// A file in the root directory of an ISO 9660 volume.
    func file(named name: String) -> Data? {
        guard let volume = sector(16), volume[volume.startIndex + 1 ..< volume.startIndex + 6] == Data("CD001".utf8) else { return nil }
        let root = volume.subdata(in: 156..<190)
        let rootSector = UInt64(root.littleEndian32(at: 2))
        let rootLength = Int(root.littleEndian32(at: 10))
        var directory = Data()
        for index in 0..<UInt64(min(max(rootLength, 2048), 8 * 2048) / 2048) {
            guard let part = sector(rootSector + index) else { break }
            directory.append(part)
        }
        var offset = 0
        while offset + 33 < directory.count {
            let length = Int(directory[offset])
            if length == 0 {
                // Records do not cross a sector; the rest of this one is padding.
                offset = (offset / 2048 + 1) * 2048
                continue
            }
            let nameLength = Int(directory[offset + 32])
            guard offset + 33 + nameLength <= directory.count else { break }
            let recordName = String(decoding: directory[(offset + 33)..<(offset + 33 + nameLength)], as: UTF8.self)
            if recordName.uppercased().split(separator: ";").first.map(String.init) == name {
                let record = directory.subdata(in: offset..<(offset + length))
                let size = Int(record.littleEndian32(at: 10))
                return sector(UInt64(record.littleEndian32(at: 2)), count: min(size, 2048))
            }
            offset += length
        }
        return nil
    }
}

/// GameCube and Wii discs carry a magic word in their header: Wii at 0x18, GameCube at 0x1C. WIA and RVZ keep a copy
/// of that header at 0x58, a GCZ says Wii in its sub-type, and a CISO starts the disc at 0x8000.
private enum Dolphin {
    static func systems(_ url: URL) -> [GameSystem] {
        guard let head = RomIdentifier.read(url, at: 0, count: 0x20) else { return [] }
        switch String(decoding: head.prefix(3), as: UTF8.self) {
        case "RVZ", "WIA":
            return systems(header: RomIdentifier.read(url, at: 0x58, count: 0x20))
        case "CIS":
            return systems(header: RomIdentifier.read(url, at: 0x8000, count: 0x20))
        default:
            if head.prefix(4) == Data([0x01, 0xC0, 0x0B, 0xB1]) {
                // GCZ: the sub-type is 0 for GameCube and 1 for Wii.
                return head.littleEndian32(at: 4) == 1 ? [.wii] : [.gamecube]
            }
            return systems(header: head)
        }
    }

    static func systems(header: Data?) -> [GameSystem] {
        guard let header, header.count >= 0x20 else { return [] }
        if header.bigEndian32(at: 0x18) == 0x5D1C_9EA3 { return [.wii] }
        if header.bigEndian32(at: 0x1C) == 0xC233_9F3D { return [.gamecube] }
        return []
    }
}

/// A CHD is compressed, so the disc's own sectors are out of reach without its codecs. Its metadata still says
/// a GD-ROM, which is Dreamcast, a DVD, which is PlayStation 2, or a CD. A CD whose first track is Mode 1 is Saturn;
/// Mode 2 is PlayStation or PlayStation 2.
private enum CHD {
    static func systems(_ url: URL) -> [GameSystem] {
        let unsure: [GameSystem] = [.playstation, .playstation2, .dreamcast, .saturn]
        guard let header = RomIdentifier.read(url, at: 0, count: 56), header.prefix(8) == Data("MComprHD".utf8) else { return unsure }
        let version = header.bigEndian32(at: 12)
        var offset = version >= 5 ? header.bigEndian64(at: 48) : header.bigEndian64(at: 36)
        var visited = 0
        while offset != 0, visited < 64, let entry = RomIdentifier.read(url, at: offset, count: 16) {
            visited += 1
            let tag = String(decoding: entry.prefix(4), as: UTF8.self)
            let length = Int(entry.bigEndian32(at: 4) & 0x00FF_FFFF)
            switch tag {
            case "CHGT", "CHGD":
                return [.dreamcast]
            case "DVD ":
                return [.playstation2]
            case "CHT2", "CHTR":
                let text = RomIdentifier.read(url, at: offset + 16, count: min(length, 256)).map { String(decoding: $0, as: UTF8.self) } ?? ""
                if text.contains("TRACK:1 ") {
                    if text.contains("TYPE:MODE1") { return [.saturn] }
                    if text.contains("TYPE:MODE2") { return [.playstation, .playstation2] }
                }
            case "CHCD":
                return [.playstation, .playstation2, .saturn]
            default:
                break
            }
            offset = entry.bigEndian64(at: 8)
        }
        return unsure
    }
}

/// The names in a zip's central directory.
private enum Zip {
    static func entries(_ url: URL) -> [String] {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value,
              size >= 22 else { return [] }
        let tailLength = min(size, 65_557)
        guard let tail = RomIdentifier.read(url, at: size - tailLength, count: Int(tailLength)) else { return [] }
        let end = Data([0x50, 0x4B, 0x05, 0x06])
        guard let found = tail.range(of: end, options: .backwards) else { return [] }
        let record = tail.subdata(in: found.lowerBound..<tail.endIndex)
        guard record.count >= 22 else { return [] }
        let count = Int(record.littleEndian16(at: 10))
        let directoryLength = Int(record.littleEndian32(at: 12))
        let directoryOffset = UInt64(record.littleEndian32(at: 16))
        guard directoryLength < 1 << 24, let directory = RomIdentifier.read(url, at: directoryOffset, count: directoryLength) else { return [] }
        var names: [String] = []
        var offset = 0
        for _ in 0..<count {
            guard offset + 46 <= directory.count, directory.littleEndian32(at: offset) == 0x0201_4B50 else { break }
            let nameLength = Int(directory.littleEndian16(at: offset + 28))
            let extraLength = Int(directory.littleEndian16(at: offset + 30))
            let commentLength = Int(directory.littleEndian16(at: offset + 32))
            guard offset + 46 + nameLength <= directory.count else { break }
            names.append(String(decoding: directory[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self))
            offset += 46 + nameLength + extraLength + commentLength
        }
        return names
    }
}

private extension Data {
    func byte(_ offset: Int) -> UInt64 { UInt64(self[startIndex + offset]) }
    func littleEndian16(at offset: Int) -> UInt16 { UInt16(byte(offset) | byte(offset + 1) << 8) }
    func littleEndian32(at offset: Int) -> UInt32 {
        UInt32(byte(offset) | byte(offset + 1) << 8 | byte(offset + 2) << 16 | byte(offset + 3) << 24)
    }
    func bigEndian32(at offset: Int) -> UInt32 {
        UInt32(byte(offset) << 24 | byte(offset + 1) << 16 | byte(offset + 2) << 8 | byte(offset + 3))
    }
    func bigEndian64(at offset: Int) -> UInt64 {
        UInt64(bigEndian32(at: offset)) << 32 | UInt64(bigEndian32(at: offset + 4))
    }
}
