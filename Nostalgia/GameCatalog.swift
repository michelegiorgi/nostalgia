import CryptoKit
import Foundation
import SQLite3

/// Where the cover of a game can be found: the URLs to try in order. The preferred cover of each source comes first,
/// OpenVGDB's then Libretro's, followed by the other covers each source has for the title, in the same order.
struct GameFacts: Sendable, Equatable {
    var coverURLs: [URL]
}

enum GameCatalog {
    static func lookup(_ game: Game) async -> GameFacts {
        await OpenVGDB.shared.prepare()
        let openVGDB = openVGDBCovers(fileName: game.fileName, stem: game.title, system: game.system)
        let libretro = await LibretroCovers.urls(system: game.system, title: game.coverTitle)
        var urls: [URL] = []
        for url in openVGDB.prefix(1) + libretro.prefix(1) + openVGDB.dropFirst() + libretro.dropFirst() where !urls.contains(url) {
            urls.append(url)
        }
        return GameFacts(coverURLs: urls)
    }

    /// The year, developer, publisher, and genre from OpenVGDB, for PlayStation, Nintendo 64, GameCube, Wii, NES, SNES, Master System, Mega Drive, and Saturn.
    static func releaseDetails(_ game: Game) -> GameDetails? {
        guard let record = openVGDB(fileName: game.fileName, stem: game.title, system: game.system) else { return nil }
        return GameDetails(
            year: record.released.flatMap(GameDetailsLookup.year(in:)),
            developer: record.developer,
            publisher: record.publisher,
            genre: record.genre.flatMap { GameDetails.genre($0.components(separatedBy: ",")) }
        )
    }

    private struct ReleaseRecord {
        var developer: String?
        var publisher: String?
        var released: String?
        var genre: String?
        var coverURL: URL?
        var score: Int
    }

    private static func openVGDB(fileName: String, stem: String, system: GameSystem) -> ReleaseRecord? {
        guard let systemID = openVGDBSystemID(system) else { return nil }
        let database = OpenVGDB.file
        let exact = exactReleases(database: database, systemID: systemID, fileName: fileName, stem: stem).first
        if let exact, exact.coverURL != nil || exact.developer != nil {
            return exact
        }
        return normalizedReleases(database: database, systemID: systemID, stem: stem).first ?? exact
    }

    /// Every cover OpenVGDB has for the game: the one `openVGDB` picks first, then the other releases of the same file,
    /// then those of the same title, each ranked as `openVGDB` ranks them.
    private static func openVGDBCovers(fileName: String, stem: String, system: GameSystem) -> [URL] {
        guard let systemID = openVGDBSystemID(system) else { return [] }
        let database = OpenVGDB.file
        let records = exactReleases(database: database, systemID: systemID, fileName: fileName, stem: stem)
            + normalizedReleases(database: database, systemID: systemID, stem: stem)
        var urls: [URL] = []
        let preferred = openVGDB(fileName: fileName, stem: stem, system: system)?.coverURL
        for url in [preferred].compactMap({ $0 }) + records.compactMap(\.coverURL) where !urls.contains(url) {
            urls.append(url)
        }
        return urls
    }

    private static func exactReleases(database: URL, systemID: Int, fileName: String, stem: String) -> [ReleaseRecord] {
        let sql = """
        SELECT r.releaseCoverFront, r.releaseDeveloper, r.releasePublisher, r.releaseDate, r.releaseGenre
        FROM ROMs m
        JOIN RELEASES r ON r.romID = m.romID
        WHERE m.systemID = ?1
          AND (m.romFileName = ?2 COLLATE NOCASE OR m.romExtensionlessFileName = ?3 COLLATE NOCASE)
        """
        return rankedRecords(database: database, sql: sql, bindings: [String(systemID), fileName, stem], regionFor: { _ in nil }, hint: stem)
    }

    private static func normalizedReleases(database: URL, systemID: Int, stem: String) -> [ReleaseRecord] {
        let wanted = normalizeTitle(stem)
        guard !wanted.isEmpty else { return [] }
        var regions: [Int64: String] = [:]
        query(database, "SELECT romID, romExtensionlessFileName, TEMPromRegion FROM ROMs WHERE systemID = ?1", [String(systemID)]) { statement in
            guard let name = text(statement, 1), normalizeTitle(name) == wanted else { return }
            let romID = sqlite3_column_int64(statement, 0)
            if regions[romID] == nil {
                regions[romID] = text(statement, 2)
            }
        }
        let ids = Array(regions.keys)
        guard !ids.isEmpty else { return [] }
        let placeholders = ids.indices.map { "?\($0 + 1)" }.joined(separator: ", ")
        let sql = """
        SELECT r.romID, r.releaseCoverFront, r.releaseDeveloper, r.releasePublisher, r.releaseDate, r.releaseGenre
        FROM RELEASES r
        WHERE r.romID IN (\(placeholders))
        """
        return rankedRecords(
            database: database,
            sql: sql,
            bindings: ids.map(String.init),
            regionFor: { statement in regions[sqlite3_column_int64(statement, 0)] },
            hint: stem,
            firstColumn: 1
        )
    }

    /// The rows as records, highest score first; rows with the same score keep the database's order.
    private static func rankedRecords(
        database: URL,
        sql: String,
        bindings: [String],
        regionFor: (OpaquePointer) -> String?,
        hint: String,
        firstColumn: Int32 = 0
    ) -> [ReleaseRecord] {
        var records: [ReleaseRecord] = []
        query(database, sql, bindings) { statement in
            let coverText = text(statement, firstColumn)
            let developer = text(statement, firstColumn + 1)
            let publisher = text(statement, firstColumn + 2)
            let released = text(statement, firstColumn + 3)
            let genre = text(statement, firstColumn + 4)
            let known = [developer, publisher, released].compactMap { $0 }.count
            let record = ReleaseRecord(
                developer: developer,
                publisher: publisher,
                released: released,
                genre: genre,
                coverURL: coverText.flatMap { URL(string: $0) },
                score: regionScore(regionFor(statement), hint: hint) + (coverText == nil ? 0 : 8) + known * 4
            )
            records.append(record)
        }
        return records.enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element)
    }

    private static func regionScore(_ region: String?, hint: String) -> Int {
        guard let region else { return 0 }
        let lowered = region.lowercased()
        for (index, preferred) in preferredRegions(hint).enumerated() where lowered.contains(preferred.lowercased()) {
            return 40 - index * 6
        }
        return 0
    }

    static func preferredRegions(_ title: String) -> [String] {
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
        TitleKey.make(raw)
    }

    private static func openVGDBSystemID(_ system: GameSystem) -> Int? {
        switch system {
        case .playstation: 38
        case .nintendo64: 23
        case .gamecube: 22
        case .wii: 28
        case .nes: 25
        case .snes: 26
        case .masterSystem: 31
        case .megaDrive: 33
        case .saturn: 34
        case .playstation2, .dreamcast, .arcade: nil
        }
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

/// OpenVGDB, the database of releases behind the covers and details of most systems. It is not shipped with the app:
/// version 29.0, its last release, is downloaded once from the project's GitHub releases into Application Support/Nostalgia.
actor OpenVGDB {
    static let shared = OpenVGDB()

    nonisolated static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Nostalgia/openvgdb.sqlite")
    }

    private static let source = URL(string: "https://github.com/OpenVGDB/OpenVGDB/releases/download/v29.0/openvgdb.zip")!

    private var attempt: Task<Bool, Never>?
    private var failed = false

    /// Downloads the database unless it is already here. A failed download is tried again only with `retry`,
    /// so one sync asks once rather than once per game.
    @discardableResult
    func prepare(retry: Bool = false) async -> Bool {
        if FileManager.default.fileExists(atPath: Self.file.path) { return true }
        if failed, retry { attempt = nil }
        let task: Task<Bool, Never>
        if let attempt {
            task = attempt
        } else {
            task = Task.detached(priority: .utility) { await Self.download() }
            attempt = task
            failed = false
        }
        let ok = await task.value
        if !ok, attempt == task { failed = true }
        return ok
    }

    private static func download() async -> Bool {
        var request = URLRequest(url: source)
        request.timeoutInterval = 60
        request.setValue("Nostalgia", forHTTPHeaderField: "User-Agent")
        guard let (zip, response) = try? await URLSession.shared.download(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
        else { return false }
        let fileManager = FileManager.default
        let folder = fileManager.temporaryDirectory.appending(path: "Nostalgia-OpenVGDB-\(UUID().uuidString)")
        defer {
            try? fileManager.removeItem(at: folder)
            try? fileManager.removeItem(at: zip)
        }
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, folder.path]
        guard (try? ditto.run()) != nil else { return false }
        ditto.waitUntilExit()
        let extracted = folder.appending(path: "openvgdb.sqlite")
        guard ditto.terminationStatus == 0,
              let handle = try? FileHandle(forReadingFrom: extracted),
              let header = try? handle.read(upToCount: 16),
              header == Data("SQLite format 3\0".utf8)
        else { return false }
        try? handle.close()
        do {
            try fileManager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fileManager.removeItem(at: file)
            try fileManager.moveItem(at: extracted, to: file)
            return true
        } catch {
            return false
        }
    }
}

enum CoverStore {
    /// The cover of a game, looked up in every source: an image downloaded once into Covers.
    static func file(for game: Game) async -> String? {
        let facts = await GameCatalog.lookup(game)
        return await file(facts)?.path
    }

    /// The cover after `current` among every cover the sources have for the game, for Look Up Again. A cover the user
    /// chose, or one no source offers any more, goes back to the preferred one; after the last alternative, so does the next.
    /// An image identical to the current one is skipped, since releases often share the same scan.
    static func next(for game: Game, after current: String?) async -> String? {
        let urls = await GameCatalog.lookup(game).coverURLs
        guard !urls.isEmpty else { return nil }
        let start = current.flatMap { path in urls.firstIndex { cacheURL(for: $0).path == path } }.map { $0 + 1 } ?? 0
        let currentData = current.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
        for offset in 0..<urls.count {
            if Task.isCancelled { return nil }
            let url = urls[(start + offset) % urls.count]
            var data = cachedData(for: url)
            if data == nil { data = await download(url) }
            guard let data, data != currentData else { continue }
            return cacheURL(for: url).path
        }
        return current
    }

    static func file(_ facts: GameFacts) async -> URL? {
        for url in facts.coverURLs {
            if Task.isCancelled { return nil }
            if cachedData(for: url) != nil {
                return cacheURL(for: url)
            }
            if await download(url) != nil {
                return cacheURL(for: url)
            }
        }
        return nil
    }

    /// Keeps an image the user chose as a cover under Covers/Custom, so it stays when the original moves.
    static func storeCustom(_ data: Data, fileExtension: String) -> String? {
        let folder = directory.appending(path: "Custom")
        let file = folder.appending(path: UUID().uuidString).appendingPathExtension(fileExtension.isEmpty ? "img" : fileExtension)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return file.path
        } catch {
            return nil
        }
    }

    /// Deletes a cover the user chose once it is replaced. Covers from the sources stay, since another game can share them.
    static func removeCustom(_ path: String?) {
        guard let path, path.hasPrefix(directory.appending(path: "Custom").path + "/") else { return }
        try? FileManager.default.removeItem(atPath: path)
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
        return directory.appending(path: name)
    }

    private static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Nostalgia/Covers")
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
