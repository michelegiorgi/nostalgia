import Foundation

extension Emulator {
    /// The version Nostalgia was set up with: its arguments, its config, and the pads were checked against it.
    /// An installed version matches when it starts with these components, so 2.1 matches 2.1 and 2.1.4.
    /// DuckStation has stayed at 0.1, so its build number is part of the tested version.
    var testedVersion: String {
        switch self {
        case .duckstation: "0.1-13282"
        case .pcsx2: "2.8"
        case .flycast: "2.7"
        case .dolphin: "2609"
        case .mupen64plus: "2.6"
        case .mesen: "2.1"
        case .blastem: "1.0"
        case .ymir: "0.4"
        case .fbneo: "1.0"
        case .mame: "0.289"
        }
    }
}

/// The version of an installed emulator, as it reports it, and how it compares with the tested one.
struct EmulatorVersion: Equatable, Sendable {
    enum Match: Sendable {
        case same, newer, older
    }

    /// The version as the emulator writes it, without a leading "v".
    var text: String
    var components: [Int]

    init?(_ text: String) {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.first == "v" || trimmed.first == "V" { trimmed.removeFirst() }
        let components = Self.components(of: trimmed)
        guard !components.isEmpty else { return nil }
        self.text = trimmed
        self.components = components
    }

    /// The leading number of each part separated by "." or "-", up to the first part with none:
    /// "0.1-12640-gbb4e9ac5e" is 0, 1, 12640, and Dolphin's "2609a" is 2609.
    private static func components(of text: String) -> [Int] {
        var result: [Int] = []
        for part in text.split(whereSeparator: { $0 == "." || $0 == "-" }) {
            guard let number = Int(part.prefix(while: \.isNumber)) else { break }
            result.append(number)
        }
        return result
    }

    /// Only as many components as the tested version has are compared, so a tested 1.0 matches 1.0.5.
    func match(_ tested: EmulatorVersion) -> Match {
        for (index, expected) in tested.components.enumerated() {
            let actual = index < components.count ? components[index] : 0
            if actual > expected { return .newer }
            if actual < expected { return .older }
        }
        return .same
    }
}

extension EmulatorVersion {
    /// Reads the version of the emulator at `path`. An application gives it in its Info.plist, except Mesen, whose
    /// Info.plist says 1.0 for every release and which writes its version in its settings when it runs. A command-line
    /// emulator prints it; each is asked the way it answers without opening a window.
    static func read(_ emulator: Emulator, at path: String?) async -> EmulatorVersion? {
        guard let path, !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        return await Task.detached(priority: .utility) {
            switch emulator {
            case .mesen:
                return mesenVersion()
            case .duckstation, .pcsx2, .flycast, .dolphin, .ymir:
                guard let info = Bundle(path: path)?.infoDictionary,
                      let text = info["CFBundleShortVersionString"] as? String
                else { return nil }
                return EmulatorVersion(text)
            case .mupen64plus:
                return printed(path, ["--help"], pattern: #"Version ([0-9][0-9.]*)"#)
            case .fbneo:
                return printed(path, ["-h"], pattern: #"FBNeo v([0-9][0-9.]*)"#)
            case .blastem:
                // Without a terminal BlastEm shows its version in a dialog and waits for a click.
                return printed(path, ["-v"], pattern: #"blastem ([0-9][0-9.]*)"#, inTerminal: true)
            case .mame:
                return printed(path, ["-version"], pattern: #"^([0-9][0-9.]*)"#)
            }
        }.value
    }

    private static func mesenVersion() -> EmulatorVersion? {
        let settings = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Mesen2/settings.json")
        guard let data = try? Data(contentsOf: settings),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = json["Version"] as? String
        else { return nil }
        return EmulatorVersion(text)
    }

    /// Runs the program with `arguments` and takes the first capture of `pattern` from what it prints.
    /// `inTerminal` runs it through `script`, which gives it a terminal. A program that hasn't answered in five
    /// seconds is stopped.
    private static func printed(_ path: String, _ arguments: [String], pattern: String,
                                inTerminal: Bool = false) -> EmulatorVersion? {
        let process = Process()
        if inTerminal {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
            process.arguments = ["-q", "/dev/null", path] + arguments
        } else {
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
        }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard let output = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines),
              let found = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              let range = Range(found.range(at: 1), in: output)
        else { return nil }
        return EmulatorVersion(String(output[range]))
    }
}
