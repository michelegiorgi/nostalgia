import Foundation

enum Scanner {
    static func scan(folders: [SourceFolder]) -> [Game] {
        let fileManager = FileManager.default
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
                guard seen.insert(path).inserted else { continue }
                games.append(Game(
                    path: path,
                    title: url.deletingPathExtension().lastPathComponent,
                    system: folder.system
                ))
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
