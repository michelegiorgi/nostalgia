import Foundation

/// The year, developer, publisher, and genre of a game, for the list and the inspector.
struct GameDetails: Codable, Hashable, Sendable {
    var year: Int?
    var developer: String?
    var publisher: String?
    var genre: String?

    var isComplete: Bool { year != nil && developer != nil && publisher != nil && genre != nil }

    /// Keeps what is already known and takes the rest from `other`.
    mutating func fill(from other: GameDetails?) {
        guard let other else { return }
        year = year ?? other.year
        developer = developer ?? other.developer
        publisher = publisher ?? other.publisher
        genre = genre ?? other.genre
    }

    /// Two genres at most, each starting with a capital and without "video game", joined as DuckStation writes them:
    /// "racing video game" becomes "Racing", and "action,adventure" becomes "Action / Adventure".
    static func genre(_ names: [String]) -> String? {
        var cleaned: [String] = []
        for name in names {
            var text = name.trimmingCharacters(in: .whitespaces)
            for suffix in [" video game", " game"] where text.lowercased().hasSuffix(suffix) {
                text = String(text.dropLast(suffix.count))
                break
            }
            guard let first = text.first else { continue }
            text = first.uppercased() + text.dropFirst()
            if !cleaned.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) {
                cleaned.append(text)
            }
        }
        return cleaned.isEmpty ? nil : cleaned.prefix(2).joined(separator: " / ")
    }
}

/// Looks up the details of every game in the library. Each field comes from the first source that has it:
/// a TOSEC year in the file name, DuckStation's game database, FinalBurn Neo's or MAME's game list, OpenVGDB, then a Wikidata snapshot
/// per system cached under Application Support/Nostalgia/Details.
enum GameDetailsLookup {
    /// With `allowNetwork` false, only local sources and an existing Wikidata snapshot are read.
    static func lookup(_ games: [Game], duckStationApp: String?, mameApp: String?, allowNetwork: Bool) async -> [Game.ID: GameDetails] {
        if allowNetwork { await OpenVGDB.shared.prepare() }
        var found: [Game.ID: GameDetails] = [:]
        var duckStation: TitleIndex?
        var missing: [GameSystem: [Game]] = [:]
        let mameSets = MameList.sets(
            games.filter { $0.emulator == .mame }.map { $0.url.deletingPathExtension().lastPathComponent },
            executable: mameApp
        )

        for game in games {
            var details = GameDetails(year: tosecYear(game.title))
            if game.system == .playstation {
                if duckStation == nil {
                    duckStation = duckStationIndex(appPath: duckStationApp) ?? TitleIndex()
                }
                details.fill(from: duckStation?.details(for: game.title, system: game.system))
            }
            let sets = game.emulator == .mame ? mameSets : ArcadeList.shared
            if game.system == .arcade, let set = sets[game.url.deletingPathExtension().lastPathComponent] {
                details.fill(from: GameDetails(year: set.year, publisher: set.manufacturer))
            }
            if !details.isComplete {
                details.fill(from: GameCatalog.releaseDetails(game))
            }
            found[game.id] = details
            if !details.isComplete {
                missing[game.system, default: []].append(game)
            }
        }

        // Three systems at a time: Wikidata's query service takes only a few queries at once from one client,
        // and each system asks five in a row.
        var queue = Array(missing.keys)[...]
        let indexes = await withTaskGroup(of: (GameSystem, TitleIndex?).self) { group in
            func start() {
                guard let system = queue.popFirst() else { return }
                group.addTask { (system, await wikidataIndex(system, allowNetwork: allowNetwork)) }
            }
            for _ in 0..<3 { start() }
            var indexes: [GameSystem: TitleIndex] = [:]
            for await (system, index) in group {
                if let index { indexes[system] = index }
                if !Task.isCancelled { start() }
            }
            return indexes
        }
        for (system, pending) in missing {
            guard let index = indexes[system] else { continue }
            for game in pending {
                found[game.id]?.fill(from: index.details(for: game.title, system: system))
            }
        }
        return found
    }

    // MARK: - Matching

    /// Normalized titles to details, and full lowercased names for an exact match first.
    struct TitleIndex: Codable {
        var titles: [String: GameDetails] = [:]
        var names: [String: GameDetails] = [:]
        var version: Int?

        mutating func add(name: String, details: GameDetails) {
            Self.merge(details, into: &names, key: name.lowercased())
            let key = TitleKey.make(name)
            guard !key.isEmpty else { return }
            Self.merge(details, into: &titles, key: key)
        }

        private static func merge(_ details: GameDetails, into map: inout [String: GameDetails], key: String) {
            guard var existing = map[key] else {
                map[key] = details
                return
            }
            if let year = details.year {
                existing.year = min(existing.year ?? year, year)
            }
            existing.fill(from: details)
            map[key] = existing
        }

        func details(for title: String, system: GameSystem) -> GameDetails? {
            if let details = names[title.lowercased()] { return details }
            if let details = titles[TitleKey.make(title)] { return details }
            // "Some Game III - The Subtitle" is often stored without the subtitle.
            // The system's years keep a series name from matching the first game on another console.
            let parts = title.components(separatedBy: " - ")
            guard parts.count > 1, let details = titles[TitleKey.make(parts[0])],
                  let year = details.year, system.years.contains(year)
            else { return nil }
            return details
        }
    }

    /// TOSEC names carry the year as a group of its own, as in "Some Game v1.001 (2000)(EON)(PAL)".
    static func tosecYear(_ title: String) -> Int? {
        guard let range = title.range(of: #"\((19[7-9]\d|20[0-4]\d)\)"#, options: .regularExpression) else { return nil }
        return Int(title[range].dropFirst().dropLast())
    }

    static func year(in text: String) -> Int? {
        guard let range = text.range(of: #"\b(19[7-9]\d|20[0-4]\d)\b"#, options: .regularExpression) else { return nil }
        return Int(text[range])
    }

    // MARK: - DuckStation

    private static func duckStationIndex(appPath: String?) -> TitleIndex? {
        let app = appPath.flatMap { $0.isEmpty ? nil : $0 } ?? "/Applications/DuckStation.app"
        let file = URL(fileURLWithPath: app).appending(path: "Contents/Resources/gamedb.yaml")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        var index = TitleIndex()
        var names: [String] = []
        var details = GameDetails()
        func flush() {
            if details != GameDetails() {
                for name in names { index.add(name: name, details: details) }
            }
            names = []
            details = GameDetails()
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if let first = line.first, first != " ", first != "#" {
                flush()
                continue
            }
            let trimmed = line.drop { $0 == " " }
            if trimmed.hasPrefix("name: ") || trimmed.hasPrefix("saveName: ") {
                if let value = quoted(trimmed) { names.append(value) }
            } else if trimmed.hasPrefix("releaseDate: ") {
                details.year = quoted(trimmed).flatMap(Self.year(in:))
            } else if trimmed.hasPrefix("developer: ") {
                details.developer = quoted(trimmed)
            } else if trimmed.hasPrefix("publisher: ") {
                details.publisher = quoted(trimmed)
            } else if trimmed.hasPrefix("genre: ") {
                details.genre = quoted(trimmed)
            }
        }
        flush()
        return index
    }

    private static func quoted(_ line: Substring) -> String? {
        guard let start = line.firstIndex(of: "\""), let end = line.lastIndex(of: "\""), start < end else { return nil }
        let value = line[line.index(after: start)..<end].trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    // MARK: - Wikidata

    private static let refreshInterval: TimeInterval = 30 * 24 * 60 * 60
    /// A snapshot from before genres is fetched again instead of waiting out its 30 days.
    private static let snapshotVersion = 2

    private static func wikidataIndex(_ system: GameSystem, allowNetwork: Bool) async -> TitleIndex? {
        let file = cacheDirectory.appending(path: "\(system.rawValue).json")
        let cached = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(TitleIndex.self, from: $0) }
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let isFresh = cached?.version == snapshotVersion
            && (modified.map { Date().timeIntervalSince($0) < refreshInterval } ?? false)
        guard allowNetwork, !isFresh || cached == nil else { return cached }
        guard let fetched = await fetchWikidata(system) else { return cached }
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(fetched) {
            try? data.write(to: file, options: .atomic)
        }
        return fetched
    }

    /// Five queries per system: titles and aliases, release dates, developers, publishers, and genres.
    /// All five must answer, or the old snapshot stays.
    private static func fetchWikidata(_ system: GameSystem) async -> TitleIndex? {
        let platform = system.wikidataID
        let games = "?item wdt:P400 wd:\(platform) ."
        guard let labels = await sparql("""
              SELECT ?item ?label WHERE {
                \(games)
                { ?item rdfs:label ?label } UNION { ?item skos:altLabel ?label }
                FILTER(LANG(?label) IN ("en", "it", "mul"))
              }
              """),
              let dates = await sparql("""
              SELECT ?item ?date ?platform WHERE {
                \(games)
                ?item p:P577 ?statement .
                ?statement ps:P577 ?date .
                OPTIONAL { ?statement pq:P400 ?platform }
              }
              """),
              let developers = await sparql(companies(games, property: "P178")),
              let publishers = await sparql(companies(games, property: "P123")),
              let genres = await sparql(genres(games))
        else { return nil }

        struct Item {
            var labels: Set<String> = []
            var own: Int?
            var unqualified: Int?
            var other: Int?
            var developers: [String] = []
            var publishers: [String] = []
            var genres: [String] = []
        }
        var items: [Substring: Item] = [:]
        for fields in labels where fields.count >= 2 {
            if let label = literal(fields[1]) { items[fields[0], default: Item()].labels.insert(label) }
        }
        let own = "<http://www.wikidata.org/entity/\(platform)>"
        for fields in dates where fields.count >= 2 {
            guard let year = Self.year(in: String(fields[1])), items[fields[0]] != nil else { continue }
            let qualifier = fields.count > 2 ? fields[2] : ""
            if qualifier == own {
                items[fields[0]]!.own = min(items[fields[0]]!.own ?? year, year)
            } else if system.years.contains(year) {
                if qualifier.isEmpty {
                    items[fields[0]]!.unqualified = min(items[fields[0]]!.unqualified ?? year, year)
                } else {
                    items[fields[0]]!.other = min(items[fields[0]]!.other ?? year, year)
                }
            }
        }
        for fields in developers where fields.count >= 2 {
            if let name = literal(fields[1]), items[fields[0]]?.developers.contains(name) == false {
                items[fields[0]]!.developers.append(name)
            }
        }
        for fields in publishers where fields.count >= 2 {
            if let name = literal(fields[1]), items[fields[0]]?.publishers.contains(name) == false {
                items[fields[0]]!.publishers.append(name)
            }
        }

        for fields in genres where fields.count >= 2 {
            if let name = literal(fields[1]), items[fields[0]]?.genres.contains(name) == false {
                items[fields[0]]!.genres.append(name)
            }
        }

        var index = TitleIndex(version: snapshotVersion)
        for item in items.values {
            let details = GameDetails(
                year: item.own ?? item.unqualified ?? item.other,
                developer: joined(item.developers),
                publisher: joined(item.publishers),
                genre: GameDetails.genre(item.genres.sorted())
            )
            guard details != GameDetails() else { continue }
            for label in item.labels { index.add(name: label, details: details) }
        }
        return index.titles.isEmpty ? nil : index
    }

    /// The English name of each developer or publisher, or its `mul` name when there is no English one.
    private static func companies(_ games: String, property: String) -> String {
        """
        SELECT ?item ?name WHERE {
          \(games)
          ?item wdt:\(property) ?company .
          OPTIONAL { ?company rdfs:label ?english FILTER(LANG(?english) = "en") }
          OPTIONAL { ?company rdfs:label ?common FILTER(LANG(?common) = "mul") }
          BIND(COALESCE(?english, ?common) AS ?name)
          FILTER(BOUND(?name))
        }
        """
    }

    /// Only values that are a video game genre: "survival horror" counts, the theme "zombie video game" does not.
    private static func genres(_ games: String) -> String {
        """
        SELECT ?item ?name WHERE {
          \(games)
          ?item wdt:P136 ?genre .
          ?genre wdt:P31 wd:Q659563 .
          OPTIONAL { ?genre rdfs:label ?english FILTER(LANG(?english) = "en") }
          OPTIONAL { ?genre rdfs:label ?common FILTER(LANG(?common) = "mul") }
          BIND(COALESCE(?english, ?common) AS ?name)
          FILTER(BOUND(?name))
        }
        """
    }

    /// Two names at most, as in "Namco, Sony Computer Entertainment".
    private static func joined(_ names: [String]) -> String? {
        names.isEmpty ? nil : names.prefix(2).joined(separator: ", ")
    }

    /// The rows of a TSV answer without its header, split into fields. One retry, since the endpoint
    /// sometimes answers a query with an empty body.
    private static func sparql(_ query: String) async -> [[Substring]]? {
        var components = URLComponents(string: "https://query.wikidata.org/sparql")!
        components.queryItems = [URLQueryItem(name: "query", value: query)]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue("text/tab-separated-values", forHTTPHeaderField: "Accept")
        request.setValue("Nostalgia/1.0 (macOS game launcher)", forHTTPHeaderField: "User-Agent")
        for _ in 0..<2 {
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8),
                  text.hasPrefix("?")
            else { continue }
            return text.split(separator: "\n").dropFirst().map { $0.split(separator: "\t", omittingEmptySubsequences: false) }
        }
        return nil
    }

    /// `"Some Game 2"@mul` becomes `Some Game 2`.
    private static func literal(_ field: Substring) -> String? {
        guard field.first == "\"", let end = field.lastIndex(of: "\""), end > field.startIndex else { return nil }
        return String(field[field.index(after: field.startIndex)..<end])
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static var cacheDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Nostalgia/Details")
    }
}

extension GameSystem {
    var wikidataID: String {
        switch self {
        case .playstation: "Q10677"
        case .playstation2: "Q10680"
        case .dreamcast: "Q184198"
        case .nintendo64: "Q184839"
        case .gamecube: "Q182172"
        case .wii: "Q8079"
        case .arcade: "Q192851"
        case .nes: "Q172742"
        case .snes: "Q183259"
        case .masterSystem: "Q209868"
        case .megaDrive: "Q10676"
        case .saturn: "Q200912"
        }
    }

    /// The years games came out on the system, to reject a date from another console.
    var years: ClosedRange<Int> {
        switch self {
        case .playstation: 1994...2006
        case .playstation2: 2000...2014
        case .dreamcast: 1998...2007
        case .nintendo64: 1996...2002
        case .gamecube: 2001...2008
        case .wii: 2006...2017
        case .arcade: 1971...2030
        case .nes: 1983...1995
        case .snes: 1990...2000
        case .masterSystem: 1985...1998
        case .megaDrive: 1988...1999
        case .saturn: 1994...2000
        }
    }
}
