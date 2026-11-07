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
                let stem = url.deletingPathExtension().lastPathComponent
                var title = stem
                var fullTitle: String?
                if folder.system == .arcade, let set = arcadeSets[stem] {
                    if set.isBIOS { continue }
                    if let name = set.title {
                        title = ArcadeList.displayTitle(name)
                        fullTitle = name
                    }
                }
                guard seen.insert(path).inserted else { continue }
                var game = Game(path: path, title: title, system: folder.system)
                game.fullTitle = fullTitle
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
}
