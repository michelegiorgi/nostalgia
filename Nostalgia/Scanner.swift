import Foundation

enum Scanner {
    /// An arcade set is titled from its emulator's game list, and a BIOS set is not a game. `arcade` defaults to
    /// FinalBurn Neo's list, read only when there is a FinalBurn Neo folder. `mame` defaults to MAME's list for the sets
    /// in MAME's folders, asked of the program at `mameApp`.
    static func scan(
        folders: [SourceFolder],
        arcade: [String: ArcadeSet]? = nil,
        mame: [String: ArcadeSet]? = nil,
        mameApp: String? = nil
    ) -> [Game] {
        let fileManager = FileManager.default
        let arcadeSets = arcade ?? (folders.contains { $0.emulator == .fbneo } ? ArcadeList.shared : [:])
        var found: [(url: URL, folder: SourceFolder)] = []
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
                found.append((url, folder))
            }
        }

        let mameSets = mame ?? MameList.sets(
            found.filter { $0.folder.emulator == .mame }.map { $0.url.deletingPathExtension().lastPathComponent },
            executable: mameApp
        )
        for (url, folder) in found {
            let path = url.standardizedFileURL.path
            let sets = folder.emulator == .mame ? mameSets : arcadeSets
            guard let game = game(at: url, system: folder.system, emulator: folder.emulator, arcade: sets),
                  seen.insert(path).inserted
            else { continue }
            games.append(game)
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
    /// `arcade` is the game list of the emulator, FinalBurn Neo's when not given.
    static func game(at url: URL, system: GameSystem, emulator: Emulator? = nil, arcade: [String: ArcadeSet]? = nil) -> Game? {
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
        var game = Game(path: url.standardizedFileURL.path, title: title, system: system, emulator: emulator)
        game.fullTitle = fullTitle
        return game
    }
}
