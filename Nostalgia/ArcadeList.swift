import Foundation

/// One set in FinalBurn Neo's or MAME's game list.
struct ArcadeSet: Sendable, Equatable {
    var title: String?
    var year: Int?
    var manufacturer: String?
    /// A BIOS set such as `neogeo`, or one of MAME's device sets such as `qsound`: in the folder, and not a game.
    var isBIOS = false
}

/// FinalBurn Neo's own game list, read from the DATs that `fbneo -dat` writes under
/// Application Support/fbneo/support/lists/dat. It names each set ("somegame" is
/// "Some Game - Subtitle") and marks the BIOS sets, such as `neogeo`, that are not games.
/// Without the DATs every archive is a game titled by its file name.
enum ArcadeList {
    static let files = ["FBNeo_-_Arcade.dat", "FBNeo_-_Neogeo.dat"]

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/fbneo/support/lists/dat")
    }

    /// Read once per launch of Nostalgia. The Arcade DAT is about 14 MB.
    static let shared: [String: ArcadeSet] = load(from: folder)

    static func load(from folder: URL) -> [String: ArcadeSet] {
        var sets: [String: ArcadeSet] = [:]
        for file in files {
            guard let text = try? String(contentsOf: folder.appending(path: file), encoding: .utf8) else { continue }
            parse(text, into: &sets)
        }
        return sets
    }

    /// The name shown for a set: FinalBurn Neo's name without the trailing groups in parentheses,
    /// which are cartridge codes, regions, and versions, and only the first of the names it lists
    /// with " / " between them. "Some Game - Subtitle/II (ABC-1234 ~ ABH-1234)" shows as
    /// "Some Game - Subtitle/II"; "First Name / Second Name / Third Name" as "First Name".
    /// A slash without spaces belongs to the title and stays.
    static func displayTitle(_ name: String) -> String {
        var title = name.trimmingCharacters(in: .whitespaces)
        while title.hasSuffix(")") || title.hasSuffix("]") {
            let open: Character = title.hasSuffix(")") ? "(" : "["
            guard let start = title.lastIndex(of: open), start > title.startIndex else { break }
            let trimmed = title[..<start].trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { break }
            title = trimmed
        }
        if let separator = title.range(of: " / ") {
            let first = title[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
            if !first.isEmpty { title = first }
        }
        return title
    }

    static func parse(_ text: String, into sets: inout [String: ArcadeSet]) {
        var name: String?
        var current = ArcadeSet()
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            // FinalBurn Neo's DATs list games; MAME's -listxml lists machines.
            if line.hasPrefix("<game ") || line.hasPrefix("<machine ") {
                name = attribute("name", in: line)
                let notGame = attribute("isbios", in: line) == "yes"
                    || attribute("isdevice", in: line) == "yes"
                    || attribute("runnable", in: line) == "no"
                current = ArcadeSet(isBIOS: notGame)
            } else if line.hasPrefix("</game>") || line.hasPrefix("</machine>") {
                if let name, sets[name] == nil { sets[name] = current }
                name = nil
            } else if name != nil {
                if let value = element("description", in: line) {
                    current.title = value
                } else if let value = element("year", in: line) {
                    current.year = Int(value.prefix(4))
                } else if let value = element("manufacturer", in: line) {
                    current.manufacturer = value
                }
            }
        }
    }

    private static func attribute(_ key: String, in line: String) -> String? {
        guard let start = line.range(of: " \(key)=\"") else { return nil }
        let rest = line[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return unescape(String(rest[..<end]))
    }

    private static func element(_ tag: String, in line: String) -> String? {
        let open = "<\(tag)>"
        let close = "</\(tag)>"
        guard line.hasPrefix(open), line.hasSuffix(close) else { return nil }
        let value = String(line.dropFirst(open.count).dropLast(close.count))
        return value.isEmpty ? nil : unescape(value)
    }

    private static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

/// MAME's own list of the sets it runs, asked of the program with `mame -listxml <set> <set> …` for the sets in
/// its folders only: the whole list is hundreds of megabytes. Each answer is kept for as long as Nostalgia runs.
enum MameList {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: ArcadeSet] = [:]
    nonisolated(unsafe) private static var asked: Set<String> = []

    /// The sets MAME knows among `names`. A name MAME does not know has no entry.
    static func sets(_ names: some Sequence<String>, executable: String?) -> [String: ArcadeSet] {
        // A set name is lowercase letters, digits, and underscores. Anything else would be read as a pattern.
        let wanted = Set(names.filter { $0.range(of: #"^[a-z0-9_]+$"#, options: .regularExpression) != nil })
        lock.lock()
        let missing = wanted.subtracting(asked).sorted()
        lock.unlock()
        if let executable, !missing.isEmpty, FileManager.default.isExecutableFile(atPath: executable) {
            var found: [String: ArcadeSet] = [:]
            var answered: [String] = []
            var start = 0
            while start < missing.count {
                let batch = Array(missing[start..<min(start + 400, missing.count)])
                start += batch.count
                guard let output = ConfigImport.run(executable, ["-listxml"] + batch, anyStatus: true) else { continue }
                ArcadeList.parse(output, into: &found)
                answered += batch
            }
            lock.lock()
            for name in answered {
                asked.insert(name)
                if let set = found[name] { known[name] = set }
            }
            lock.unlock()
        }
        lock.lock()
        defer { lock.unlock() }
        return known.filter { wanted.contains($0.key) }
    }
}
