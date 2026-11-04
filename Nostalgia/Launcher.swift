import Foundation

enum LaunchError: LocalizedError, Sendable {
    case missingApp(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missingApp(let name):
            return "\(name) non è stato trovato. Indica l'applicazione nelle Impostazioni."
        case .failed(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Il comando open non è riuscito." : trimmed
        }
    }
}

enum CueSheet {
    /// Prima traccia indicata dal cue, se il file esiste accanto al foglio.
    static func primaryImage(forCue cuePath: String) -> String? {
        let cueURL = URL(fileURLWithPath: cuePath)
        guard let text = read(cueURL) else { return nil }
        let directory = cueURL.deletingLastPathComponent()
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.uppercased().hasPrefix("FILE") else { continue }
            let rest = trimmed.dropFirst(4).trimmingCharacters(in: .whitespaces)
            let name: String
            if rest.hasPrefix("\"") {
                let quoted = rest.dropFirst()
                guard let end = quoted.firstIndex(of: "\"") else { continue }
                name = String(quoted[..<end])
            } else {
                name = String(rest.split(separator: " ").first ?? "")
            }
            guard !name.isEmpty else { continue }
            let image = directory.appendingPathComponent(name).standardizedFileURL
            if FileManager.default.fileExists(atPath: image.path) {
                return image.path
            }
        }
        return nil
    }

    private static func read(_ url: URL) -> String? {
        if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .isoLatin1)
    }
}

enum Launcher {
    static func bootPath(for game: Game) -> String {
        guard game.system == .playstation2, game.url.pathExtension.lowercased() == "cue" else {
            return game.path
        }
        return CueSheet.primaryImage(forCue: game.path) ?? game.path
    }

    static func arguments(for game: Game) -> [String] {
        let path = bootPath(for: game)
        switch game.system.emulator {
        case .duckstation, .pcsx2:
            return ["--", path]
        case .flycast:
            return [path]
        case .dolphin:
            return ["--batch", "--exec=\(path)"]
        }
    }

    static func openArguments(appPath: String, game: Game) -> [String] {
        // Flycast su macOS scarta argv e carica solo i documenti aperti con openFile:.
        if game.system.emulator == .flycast {
            return ["-a", appPath, bootPath(for: game)]
        }
        return ["-a", appPath, "--args"] + arguments(for: game)
    }

    static func launch(appPath: String?, game: Game) throws {
        guard let appPath, !appPath.isEmpty, FileManager.default.fileExists(atPath: appPath) else {
            throw LaunchError.missingApp(game.system.emulator.displayName)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = openArguments(appPath: appPath, game: game)
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            throw LaunchError.failed(String(data: data, encoding: .utf8) ?? "")
        }
    }
}
