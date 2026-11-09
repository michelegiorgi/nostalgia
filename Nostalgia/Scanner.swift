import Foundation

enum Scanner {
    /// An arcade set is titled from FinalBurn Neo's game list, and a BIOS set is not a game.
    /// `arcade` defaults to that list, read only when there is an Arcade folder.
    static func scan(folders: [SourceFolder], arcade: [String: ArcadeSet]? = nil) -> [Game] {
        let fileManager = FileManager.default
        let arcadeSets = arcade ?? (folders.contains { $0.system == .arcade } ? ArcadeList.shared : [:])
        var games: [Game] = []
        var seen: Set<String> = []

        for folder in folders {
            let root = URL(fileURLWithPath: folder.path, isDirectory: true)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            let allowed = folder.system.bootExtensions
            for case let url as URL in enumerator {
                let ext = url.pathExtension.lowercased()
                guard allowed.contains(ext) else { continue }
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isHiddenKey])
                if values?.isHidden == true || values?.isRegularFile == false { continue }
                let path = url.standardizedFileURL.path
                guard let game = game(at: url, system: folder.system, arcade: arcadeSets),
                      seen.insert(path).inserted
                else { continue }
                games.append(game)
            }
        }

        return games.sorted { lhs, rhs in
            let byTitle = lhs.title.localizedStandardCompare(rhs.title)
            if byTitle == .orderedSame {
                return lhs.systemTitle.localizedStandardCompare(rhs.systemTitle) == .orderedAscending
            }
            return byTitle == .orderedAscending
        }
    }

    /// The game a boot file is, titled as a scan titles it, or nil for a BIOS set.
    static func game(at url: URL, system: GameSystem, arcade: [String: ArcadeSet]? = nil) -> Game? {
        let stem = url.deletingPathExtension().lastPathComponent
        var title = stem
        var fullTitle: String?
        if system == .arcade, let set = (arcade ?? ArcadeList.shared)[stem] {
            if set.isBIOS { return nil }
            if let name = set.title {
                title = ArcadeList.displayTitle(name)
                fullTitle = name
            }
        }
        var game = Game(path: url.standardizedFileURL.path, title: title, system: system)
        game.fullTitle = fullTitle
        return game
    }
}
