import Foundation

/// A title reduced for matching across databases: no tags in parentheses or brackets, no version,
/// the trailing article moved to the front, lowercased, with punctuation as single spaces.
enum TitleKey {
    static func make(_ raw: String) -> String {
        var stripped = ""
        var depth = 0
        for character in raw {
            if character == "(" || character == "[" {
                depth += 1
                stripped.append(" ")
            } else if character == ")" || character == "]" {
                depth = max(0, depth - 1)
            } else if depth == 0 {
                stripped.append(character)
            }
        }
        var title = stripped.replacingOccurrences(of: #"\bv\d+(\.\d+)*\b"#, with: " ", options: .regularExpression)
        // "Some Game, The - The Subtitle" sorts its article last.
        if let match = title.range(of: #", (The|A|An)\b"#, options: [.regularExpression, .caseInsensitive]) {
            let article = title[match].dropFirst(2)
            title = article + " " + title[..<match.lowerBound] + title[match.upperBound...]
        }
        title = title.lowercased().replacingOccurrences(of: "&", with: " and ")
        return title.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}

/// Libretro's named box art, found by title instead of the exact Redump file name.
/// The file listing of each repository's Named_Boxarts folder is fetched once and cached
/// under Application Support/Nostalgia/Covers/Index; the images themselves are fetched one at a time.
enum LibretroCovers {
    /// Every box art for the title, the best match first. Without the listing, only the exact name is tried.
    static func urls(system: GameSystem, title: String) async -> [URL] {
        let names = await Listing.shared.names(for: system)
        let files = names.map { ranked(in: $0, title: title) } ?? []
        return (files.isEmpty ? [fileName(title)] : files).compactMap { url(repository: system.libretroRepository, file: $0) }
    }

    /// Libretro's file name for a title: each of &*/:`<>?\|" becomes an underscore,
    /// so "First Name / Second-Name" is stored as "First Name _ Second-Name.png".
    static func fileName(_ title: String) -> String {
        let replaced = Set("&*/:`<>?\\|\"")
        return String(title.map { replaced.contains($0) ? "_" : $0 }) + ".png"
    }

    private static func url(repository: String, file: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._()")
        let encoded = file.addingPercentEncoding(withAllowedCharacters: allowed) ?? file
        return URL(string: "https://raw.githubusercontent.com/libretro-thumbnails/\(repository)/master/Named_Boxarts/\(encoded)")
    }

    /// The exact name first, then every file with the same title by region, a demo or prototype only when nothing else matches.
    static func ranked(in names: [String], title: String) -> [String] {
        let exact = fileName(title).lowercased()
        var matches: [(name: String, score: Int)] = []
        if let match = names.first(where: { $0.lowercased() == exact }) { matches.append((match, .max)) }
        let wanted = TitleKey.make(title)
        let regions = GameCatalog.preferredRegions(title).map { $0.lowercased() }
        for name in names where !wanted.isEmpty && TitleKey.make(String(name.dropLast(4))) == wanted && name.lowercased() != exact {
            let lowered = name.lowercased()
            var score = 0
            if let rank = regions.firstIndex(where: { lowered.contains("(\($0)") || lowered.contains(", \($0)") }) {
                score += 100 - rank * 10
            }
            if lowered.range(of: #"\((demo|beta|proto|sample|taikenban|trial|kiosk|preview)"#, options: .regularExpression) != nil {
                score -= 200
            }
            score -= name.count / 20
            matches.append((name, score))
        }
        let ranked = matches.enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element)
        let kept = ranked.filter { $0.score > -100 }
        return (kept.isEmpty ? ranked.prefix(1).map { $0 } : kept).map(\.name)
    }

    private actor Listing {
        static let shared = Listing()
        private static let refreshInterval: TimeInterval = 30 * 24 * 60 * 60

        private var loaded: [GameSystem: [String]] = [:]
        private var pending: [GameSystem: Task<[String]?, Never>] = [:]

        func names(for system: GameSystem) async -> [String]? {
            if let names = loaded[system] { return names }
            if let task = pending[system] { return await task.value }
            let task = Task { await Self.load(system) }
            pending[system] = task
            let names = await task.value
            pending[system] = nil
            if let names { loaded[system] = names }
            return names
        }

        private static func load(_ system: GameSystem) async -> [String]? {
            let file = FileManager.default.homeDirectoryForCurrentUser
                .appending(path: "Library/Application Support/Nostalgia/Covers/Index")
                .appending(path: "\(system.rawValue).json")
            let cached = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let cached, let modified, Date().timeIntervalSince(modified) < refreshInterval {
                return cached
            }
            guard let fetched = await fetch(system.libretroRepository) else { return cached }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(fetched) {
                try? data.write(to: file, options: .atomic)
            }
            return fetched
        }

        /// Two calls to GitHub's tree API: the repository root, then the Named_Boxarts folder.
        private static func fetch(_ repository: String) async -> [String]? {
            struct Tree: Decodable {
                struct Entry: Decodable {
                    var path: String
                    var type: String
                    var sha: String
                }
                var tree: [Entry]
            }
            func tree(_ reference: String) async -> Tree? {
                guard let url = URL(string: "https://api.github.com/repos/libretro-thumbnails/\(repository)/git/trees/\(reference)") else {
                    return nil
                }
                var request = URLRequest(url: url)
                request.timeoutInterval = 30
                request.setValue("Nostalgia", forHTTPHeaderField: "User-Agent")
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                guard let (data, response) = try? await URLSession.shared.data(for: request),
                      let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode)
                else { return nil }
                return try? JSONDecoder().decode(Tree.self, from: data)
            }
            guard let root = await tree("master"),
                  let folder = root.tree.first(where: { $0.path == "Named_Boxarts" && $0.type == "tree" }),
                  let boxarts = await tree(folder.sha)
            else { return nil }
            let names = boxarts.tree.filter { $0.type == "blob" && $0.path.lowercased().hasSuffix(".png") }.map(\.path)
            return names.isEmpty ? nil : names
        }
    }
}

extension GameSystem {
    var libretroRepository: String {
        switch self {
        case .playstation: "Sony_-_PlayStation"
        case .playstation2: "Sony_-_PlayStation_2"
        case .dreamcast: "Sega_-_Dreamcast"
        case .nintendo64: "Nintendo_-_Nintendo_64"
        case .gamecube: "Nintendo_-_GameCube"
        case .wii: "Nintendo_-_Wii"
        case .arcade: "FBNeo_-_Arcade_Games"
        case .nes: "Nintendo_-_Nintendo_Entertainment_System"
        case .snes: "Nintendo_-_Super_Nintendo_Entertainment_System"
        case .masterSystem: "Sega_-_Master_System_-_Mark_III"
        case .megaDrive: "Sega_-_Mega_Drive_-_Genesis"
        case .saturn: "Sega_-_Saturn"
        }
    }
}
