import CryptoKit
import Foundation
import SQLite3

struct GameFacts: Sendable, Equatable {
    var title: String
    var developer: String?
    var publisher: String?
    var genre: String?
    var released: String?
    var summary: String?
    var coverFile: URL?
    var coverURLs: [URL]
    var coverSource: String?
}

enum GameCatalog {
    static func lookup(_ game: Game) -> GameFacts {
        var facts = GameFacts(
            title: game.title,
            developer: nil,
            publisher: nil,
            genre: nil,
            released: nil,
            summary: nil,
            coverFile: nil,
            coverURLs: [],
            coverSource: nil
        )
        var hasCatalogTitle = false
        if let local = openEmu(matching: game.fileName) {
            if let title = local.title {
                facts.title = title
                hasCatalogTitle = true
            }
            facts.summary = local.summary
            facts.coverFile = local.coverFile
            if local.coverFile != nil {
                facts.coverSource = "OpenEmu"
            }
        }
        if let record = openVGDB(fileName: game.fileName, stem: game.title, system: game.system) {
            if !hasCatalogTitle, let title = record.title {
                facts.title = title
            }
            facts.developer = facts.developer ?? record.developer
            facts.publisher = facts.publisher ?? record.publisher
            facts.genre = facts.genre ?? record.genre
            facts.released = facts.released ?? record.released
            facts.summary = facts.summary ?? record.summary
            if facts.coverFile == nil, let cover = record.coverURL {
                facts.coverURLs.append(cover)
                facts.coverSource = "OpenVGDB"
            }
        }
        if facts.coverFile == nil, let libretro = libretroURL(system: game.system, title: game.title) {
            facts.coverURLs.append(libretro)
            if facts.coverSource == nil {
                facts.coverSource = "Libretro Thumbnails"
            }
        }
        return facts
    }

    private static func openEmu(matching fileName: String) -> (title: String?, summary: String?, coverFile: URL?)? {
        let database = support.appending(path: "OpenEmu/Game Library/Library.storedata")
        let artwork = support.appending(path: "OpenEmu/Game Library/Artwork")
        let sql = """
        SELECT r.ZLOCATION, g.ZGAMETITLE, g.ZGAMEDESCRIPTION, i.ZRELATIVEPATH
        FROM ZROM r
        JOIN ZGAME g ON g.Z_PK = r.ZGAME
        LEFT JOIN ZIMAGE i ON i.Z_PK = g.ZBOXIMAGE
        """
        var match: (title: String?, summary: String?, coverFile: URL?)?
        query(database, sql, []) { statement in
            guard match == nil else { return }
            guard let location = text(statement, 0), fileNameMatches(location, fileName) else { return }
            let relative = text(statement, 3)
            let cover = relative.map { artwork.appending(path: $0) }
            let existing = cover.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            match = (text(statement, 1), text(statement, 2), existing)
        }
        return match
    }

    private struct ReleaseRecord {
        var title: String?
        var developer: String?
        var publisher: String?
        var genre: String?
        var released: String?
        var summary: String?
        var coverURL: URL?
        var score: Int
    }

    private static func openVGDB(fileName: String, stem: String, system: GameSystem) -> (
        title: String?,
        developer: String?,
        publisher: String?,
        genre: String?,
        released: String?,
        summary: String?,
        coverURL: URL?
    )? {
        guard let systemID = openVGDBSystemID(system) else { return nil }
        let database = support.appending(path: "OpenEmu/openvgdb.sqlite")
        let exact = exactRelease(database: database, systemID: systemID, fileName: fileName, stem: stem)
        if let exact, exact.coverURL != nil || exact.summary != nil || exact.developer != nil {
            return (exact.title, exact.developer, exact.publisher, exact.genre, exact.released, exact.summary, exact.coverURL)
        }
        let record = normalizedRelease(database: database, systemID: systemID, stem: stem) ?? exact
        guard let record else { return nil }
        return (record.title, record.developer, record.publisher, record.genre, record.released, record.summary, record.coverURL)
    }

    private static func exactRelease(database: URL, systemID: Int, fileName: String, stem: String) -> ReleaseRecord? {
        let sql = """
        SELECT r.releaseTitleName, r.releaseCoverFront, r.releaseDescription,
               r.releaseDeveloper, r.releasePublisher, r.releaseGenre, r.releaseDate
        FROM ROMs m
        JOIN RELEASES r ON r.romID = m.romID
        WHERE m.systemID = ?1
          AND (m.romFileName = ?2 COLLATE NOCASE OR m.romExtensionlessFileName = ?3 COLLATE NOCASE)
        """
        return bestRecord(database: database, sql: sql, bindings: [String(systemID), fileName, stem], regionFor: { _ in nil }, hint: stem)
    }

    private static func normalizedRelease(database: URL, systemID: Int, stem: String) -> ReleaseRecord? {
        let wanted = normalizeTitle(stem)
        guard !wanted.isEmpty else { return nil }
        var regions: [Int64: String] = [:]
        query(database, "SELECT romID, romExtensionlessFileName, TEMPromRegion FROM ROMs WHERE systemID = ?1", [String(systemID)]) { statement in
            guard let name = text(statement, 1), normalizeTitle(name) == wanted else { return }
            let romID = sqlite3_column_int64(statement, 0)
            if regions[romID] == nil {
                regions[romID] = text(statement, 2)
            }
        }
        let ids = Array(regions.keys)
        guard !ids.isEmpty else { return nil }
        let placeholders = ids.indices.map { "?\($0 + 1)" }.joined(separator: ", ")
        let sql = """
        SELECT r.romID, r.releaseTitleName, r.releaseCoverFront, r.releaseDescription,
               r.releaseDeveloper, r.releasePublisher, r.releaseGenre, r.releaseDate
        FROM RELEASES r
        WHERE r.romID IN (\(placeholders))
        """
        return bestRecord(
            database: database,
            sql: sql,
            bindings: ids.map(String.init),
            regionFor: { statement in regions[sqlite3_column_int64(statement, 0)] },
            hint: stem,
            titleIndex: 1
        )
    }

    private static func bestRecord(
        database: URL,
        sql: String,
        bindings: [String],
        regionFor: (OpaquePointer) -> String?,
        hint: String,
        titleIndex: Int32 = 0
    ) -> ReleaseRecord? {
        var best: ReleaseRecord?
        query(database, sql, bindings) { statement in
            let coverText = text(statement, titleIndex + 1)
            let summary = text(statement, titleIndex + 2)
            let regionBonus = regionScore(regionFor(statement), hint: hint)
            let record = ReleaseRecord(
                title: text(statement, titleIndex),
                developer: text(statement, titleIndex + 3),
                publisher: text(statement, titleIndex + 4),
                genre: text(statement, titleIndex + 5),
                released: text(statement, titleIndex + 6),
                summary: summary,
                coverURL: coverText.flatMap { URL(string: $0) },
                score: regionBonus + (coverText == nil ? 0 : 8) + (summary == nil ? 0 : 20) + (text(statement, titleIndex + 3) == nil ? 0 : 4)
            )
            if best == nil || record.score > best!.score {
                best = record
            }
        }
        return best
    }

    private static func regionScore(_ region: String?, hint: String) -> Int {
        guard let region else { return 0 }
        let lowered = region.lowercased()
        for (index, preferred) in preferredRegions(hint).enumerated() where lowered.contains(preferred.lowercased()) {
            return 40 - index * 6
        }
        return 0
    }

    private static func preferredRegions(_ title: String) -> [String] {
        let tokens = Set(title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let known = [
            ("europe", "Europe"),
            ("italy", "Italy"),
            ("usa", "USA"),
            ("japan", "Japan"),
            ("france", "France"),
            ("germany", "Germany"),
            ("spain", "Spain"),
            ("australia", "Australia"),
            ("uk", "UK"),
        ]
        var found: [String] = []
        for (token, name) in known where tokens.contains(token) {
            found.append(name)
        }
        for fallback in ["Europe", "Italy", "USA"] where !found.contains(fallback) {
            found.append(fallback)
        }
        return found
    }

    private static func normalizeTitle(_ raw: String) -> String {
        var stripped = ""
        var depth = 0
        for character in raw {
            if character == "(" || character == "[" {
                depth += 1
                stripped.append(" ")
                continue
            }
            if character == ")" || character == "]" {
                depth = max(0, depth - 1)
                continue
            }
            if depth == 0 {
                stripped.append(character)
            }
        }
        return stripped.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    private static func openVGDBSystemID(_ system: GameSystem) -> Int? {
        switch system {
        case .playstation: 38
        case .gamecube: 22
        case .wii: 28
        case .playstation2, .dreamcast: nil
        }
    }

    private static func libretroURL(system: GameSystem, title: String) -> URL? {
        let repo: String
        switch system {
        case .playstation: repo = "Sony_-_PlayStation"
        case .playstation2: repo = "Sony_-_PlayStation_2"
        case .dreamcast: repo = "Sega_-_Dreamcast"
        case .gamecube: repo = "Nintendo_-_GameCube"
        case .wii: repo = "Nintendo_-_Wii"
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._()")
        let encoded = (title + ".png").addingPercentEncoding(withAllowedCharacters: allowed) ?? (title + ".png")
        return URL(string: "https://raw.githubusercontent.com/libretro-thumbnails/\(repo)/master/Named_Boxarts/\(encoded)")
    }

    private static var support: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
    }

    private static func fileNameMatches(_ location: String, _ fileName: String) -> Bool {
        let raw = URL(string: location)?.lastPathComponent ?? (location as NSString).lastPathComponent
        let decoded = raw.removingPercentEncoding ?? raw
        return decoded.caseInsensitiveCompare(fileName) == .orderedSame
    }

    private static func query(_ database: URL, _ sql: String, _ bindings: [String], _ row: (OpaquePointer) -> Void) {
        guard FileManager.default.fileExists(atPath: database.path) else { return }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let handle else { return }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 300)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        let destructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in bindings.enumerated() {
            sqlite3_bind_text(statement, Int32(index + 1), value, -1, destructor)
        }
        while sqlite3_step(statement) == SQLITE_ROW {
            row(statement)
        }
    }

    private static func text(_ statement: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL, let raw = sqlite3_column_text(statement, index) else {
            return nil
        }
        let value = String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

enum CoverStore {
    struct Payload: Sendable {
        var data: Data
        var source: String
    }

    static func load(_ facts: GameFacts) async -> Payload? {
        if let file = facts.coverFile, let data = try? Data(contentsOf: file), looksLikeImage(data) {
            return Payload(data: data, source: facts.coverSource ?? "OpenEmu")
        }
        for url in facts.coverURLs {
            if Task.isCancelled { return nil }
            if let cached = cachedData(for: url) {
                return Payload(data: cached, source: sourceName(for: url, fallback: facts.coverSource))
            }
            if let downloaded = await download(url) {
                return Payload(data: downloaded, source: sourceName(for: url, fallback: facts.coverSource))
            }
        }
        return nil
    }

    private static func sourceName(for url: URL, fallback: String?) -> String {
        if url.host?.contains("githubusercontent.com") == true { return "Libretro Thumbnails" }
        if url.host?.contains("gamefaqs") == true || url.host?.contains("gamespot") == true { return "OpenVGDB" }
        return fallback ?? "Copertina"
    }

    private static func download(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Nostalgia", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              looksLikeImage(data)
        else { return nil }
        let destination = cacheURL(for: url)
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: destination, options: .atomic)
        return data
    }

    private static func cachedData(for url: URL) -> Data? {
        let file = cacheURL(for: url)
        guard let data = try? Data(contentsOf: file), looksLikeImage(data) else { return nil }
        return data
    }

    private static func cacheURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined() + ".img"
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Nostalgia/Covers")
            .appending(path: name)
    }

    private static func looksLikeImage(_ data: Data) -> Bool {
        guard data.count > 32 else { return false }
        let prefix = [UInt8](data.prefix(8))
        if prefix.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return true }
        if prefix.starts(with: [0xFF, 0xD8, 0xFF]) { return true }
        if prefix.starts(with: [0x47, 0x49, 0x46]) { return true }
        if prefix.starts(with: [0x52, 0x49, 0x46, 0x46]) { return true }
        return false
    }
}
