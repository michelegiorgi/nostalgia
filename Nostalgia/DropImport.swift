import Foundation

/// Puts a dropped game in a folder of its system's emulator; see docs/adr/0015-drop-import.md.
enum DropImport {
    /// The folder a game of `system` goes in: the first folder of the system, for Arcade the first of the emulator
    /// whose list knows the set. Nil when the system has no folder yet.
    static func folder(for system: GameSystem, emulator: Emulator?, in folders: [SourceFolder]) -> SourceFolder? {
        let ofSystem = folders.filter { $0.system == system }
        if let emulator, let folder = ofSystem.first(where: { $0.emulator == emulator }) { return folder }
        return ofSystem.first
    }

    enum Outcome: Equatable, Sendable {
        /// The boot file's new place.
        case placed(URL)
        /// The game is already in that folder.
        case alreadyThere
        /// A file of the same name is already in that folder; nothing was moved.
        case taken(String)
        case failed(String)
    }

    /// Moves the game's files into `folder`, or copies them when they are on another volume, as the Finder does.
    /// A game of one file goes in the folder itself. A game of several files goes in a folder named after its boot file,
    /// with the tracks where the boot file names them, and so does every Saturn disc, which docs/adr/0003 keeps in a folder of
    /// its own. Nothing is overwritten, and a game half moved is moved back.
    static func place(_ match: RomMatch, system: GameSystem, in folder: URL) -> Outcome {
        let fileManager = FileManager.default
        let root = folder.standardizedFileURL
        let source = match.url.standardizedFileURL
        if source.path.hasPrefix(root.path + "/") { return .alreadyThere }

        let sourceDirectory = source.deletingLastPathComponent()
        let ownFolder = match.files.count > 1 || system == .saturn
        let target = ownFolder ? root.appending(path: source.deletingPathExtension().lastPathComponent, directoryHint: .isDirectory) : root
        let moves = match.files.map { file -> (from: URL, to: URL) in
            let file = file.standardizedFileURL
            let relative = file.path.hasPrefix(sourceDirectory.path + "/")
                ? String(file.path.dropFirst(sourceDirectory.path.count + 1))
                : file.lastPathComponent
            return (file, target.appending(path: relative))
        }

        if ownFolder, fileManager.fileExists(atPath: target.path) { return .taken(target.lastPathComponent) }
        if let taken = moves.first(where: { fileManager.fileExists(atPath: $0.to.path) }) {
            return .taken(taken.to.lastPathComponent)
        }

        let copying = volume(of: source) != volume(of: root)
        var done: [(from: URL, to: URL)] = []
        do {
            if ownFolder { try fileManager.createDirectory(at: target, withIntermediateDirectories: false) }
            for move in moves {
                try fileManager.createDirectory(at: move.to.deletingLastPathComponent(), withIntermediateDirectories: true)
                if copying {
                    try fileManager.copyItem(at: move.from, to: move.to)
                } else {
                    try fileManager.moveItem(at: move.from, to: move.to)
                }
                done.append(move)
            }
        } catch {
            for move in done.reversed() {
                if copying {
                    try? fileManager.removeItem(at: move.to)
                } else {
                    try? fileManager.moveItem(at: move.to, to: move.from)
                }
            }
            if ownFolder { try? fileManager.removeItem(at: target) }
            return .failed(error.localizedDescription)
        }
        return .placed(moves[0].to)
    }

    private static func volume(of url: URL) -> NSObject? {
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path), probe.path != "/" {
            probe.deleteLastPathComponent()
        }
        return (try? probe.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
    }
}

/// A dropped game and the system it goes in, the first of its systems until the user chooses another.
struct DropChoice: Identifiable, Sendable {
    var id: URL { match.url }
    let match: RomMatch
    var system: GameSystem
}

/// The alert after a drop that did not add every game.
struct DropReport: Identifiable, Sendable {
    let id = UUID()
    let title: String
    let message: String
    /// A game was left out because its emulator is turned off, so the alert opens Settings.
    var offersSettings = false
}
