import Foundation

/// The library as the last rebuild or sync left it, with the user's edits, in Application Support/Nostalgia/Library.json.
/// Opening Nostalgia reads only this file: no folder is scanned and no database is matched until the user asks.
enum LibraryStore {
    private struct Contents: Codable {
        var version: Int
        var games: [Game]
    }

    private static let version = 1

    /// Nil when there is no library yet, or one written in a format this version does not read.
    static func load() -> [Game]? {
        guard let data = try? Data(contentsOf: file),
              let contents = try? JSONDecoder().decode(Contents.self, from: data),
              contents.version == version
        else { return nil }
        return contents.games
    }

    static func save(_ games: [Game]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Contents(version: version, games: games)) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Nostalgia/Library.json")
    }
}

/// A value of a game that can be edited in the inspector and looked up again from the sources.
enum GameField: String, CaseIterable, Sendable {
    case title, year, developer, publisher, genre, cover
}
