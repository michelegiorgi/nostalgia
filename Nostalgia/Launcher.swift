import AppKit
import Foundation

enum LaunchError: LocalizedError, Sendable {
    case missingApp(Emulator)
    case failed(String)
    case exited(Emulator, status: Int32, output: String)

    var errorDescription: String? {
        switch self {
        case .missingApp(let emulator):
            let kind = emulator.isCommandLine ? "program" : "application"
            return "\(emulator.displayName) was not found. Choose the \(kind) in Settings."
        case .failed(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "The open command failed." : trimmed
        case .exited(let emulator, let status, let output):
            let lines = output
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let errors = lines.filter { $0.localizedCaseInsensitiveContains("error") }
            let shown = (errors.isEmpty ? lines : errors).suffix(4).joined(separator: "\n")
            let summary = "\(emulator.displayName) quit with status \(status)."
            return shown.isEmpty ? summary : "\(summary)\n\n\(shown)"
        }
    }
}

enum CueSheet {
    /// The first track named by the cue, when that file sits beside the sheet.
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

/// Window, or full screen on a monitor. Monitor 1 is the display that shows the menu bar.
enum LaunchDisplay: Hashable, Sendable {
    case window
    case fullScreen(monitor: Int)

    init(stored: String?) {
        guard let stored, let monitor = Int(stored), monitor >= 1 else {
            self = .window
            return
        }
        self = .fullScreen(monitor: monitor)
    }

    var stored: String {
        switch self {
        case .window: "window"
        case .fullScreen(let monitor): String(monitor)
        }
    }

    var monitorNumber: Int? {
        if case .fullScreen(let monitor) = self { return monitor }
        return nil
    }

    func resolved(screenCount: Int) -> LaunchDisplay {
        switch self {
        case .window:
            .window
        case .fullScreen(let monitor):
            monitor >= 1 && monitor <= screenCount ? self : .window
        }
    }
}

/// A connected monitor, in the same order as `NSScreen.screens`, with a window origin the emulators understand.
struct MonitorFrame: Identifiable, Hashable, Sendable {
    var number: Int
    var name: String = ""
    var originX: Int
    var originY: Int
    var width: Int
    var height: Int
    /// Top-left of the display, in the same coordinates as the window origin.
    var screenX: Int = 0
    var screenY: Int = 0

    var id: Int { number }

    /// "Full Screen on <display name>". A display without a name, or one that shares its name
    /// with another connected display, is told apart by its number.
    func menuTitle(among monitors: [MonitorFrame]) -> String {
        if name.isEmpty { return "Full Screen on Monitor \(number)" }
        let shared = monitors.contains { $0.number != number && $0.name == name }
        return shared ? "Full Screen on \(name) (\(number))" : "Full Screen on \(name)"
    }

    @MainActor
    static func connected() -> [MonitorFrame] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        return screens.enumerated().map { offset, screen in
            let frame = screen.frame
            let margin: CGFloat = 48
            return MonitorFrame(
                number: offset + 1,
                name: screen.localizedName,
                originX: Int((frame.minX + margin).rounded()),
                originY: Int((primary.frame.maxY - frame.maxY + margin).rounded()),
                width: Int(frame.width.rounded()),
                height: Int(frame.height.rounded()),
                screenX: Int(frame.minX.rounded()),
                screenY: Int((primary.frame.maxY - frame.maxY).rounded())
            )
        }
    }
}

/// The emulator application a launch handed off to. `open` returns before that application exits.
struct LaunchedEmulator: Equatable, Sendable {
    var path: String
    var bundleIdentifier: String?

    init(path: String, bundleIdentifier: String?) {
        self.path = Self.normalize(path)
        self.bundleIdentifier = bundleIdentifier
    }

    init(appPath: String) {
        self.init(path: appPath, bundleIdentifier: Bundle(url: URL(fileURLWithPath: appPath))?.bundleIdentifier)
    }

    func matches(bundleIdentifier: String?, bundlePath: String?) -> Bool {
        if let bundleIdentifier, let expected = self.bundleIdentifier, bundleIdentifier == expected {
            return true
        }
        guard let bundlePath else { return false }
        return Self.normalize(bundlePath) == path
    }

    func matches(_ application: NSRunningApplication) -> Bool {
        matches(bundleIdentifier: application.bundleIdentifier, bundlePath: application.bundleURL?.path)
    }

    private static func normalize(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }
}

/// An emulator Nostalgia started as its own child process. Its output is drained as it arrives,
/// because a full pipe would stall the emulator, and the last few kilobytes are kept for an error.
final class EmulatorProcess: @unchecked Sendable {
    let emulator: Emulator
    private let process: Process
    private let lock = NSLock()
    private var tail = Data()
    private var status: Int32?
    private static let tailLimit = 8192

    init(emulator: Emulator, process: Process) {
        self.emulator = emulator
        self.process = process
    }

    var output: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: tail, as: UTF8.self)
    }

    /// The exit status, once the process has ended.
    var exitStatus: Int32? {
        lock.lock()
        defer { lock.unlock() }
        return status
    }

    fileprivate func finish(_ exitStatus: Int32) {
        lock.lock()
        defer { lock.unlock() }
        status = exitStatus
    }

    fileprivate func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        tail.append(data)
        if tail.count > Self.tailLimit {
            tail.removeFirst(tail.count - Self.tailLimit)
        }
    }

    /// A command-line emulator gets SIGTERM: Mupen64Plus, FinalBurn Neo, and BlastEm close the game and save before they exit.
    /// Mesen and Ymir ignore SIGTERM and SIGINT, so they are asked to quit as an application, as Command-Q would.
    /// MAME ignores both signals and the request to quit as well, so it is asked through its stop file; see `MameStop`.
    func terminate() {
        guard process.isRunning else { return }
        if emulator == .mame {
            MameStop.request()
            // A MAME that has not seen the stop file by then is not running its frames, and is ended.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [process] in
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        } else if emulator.isCommandLine {
            process.terminate()
        } else {
            quitApplication(attempts: 20)
        }
    }

    /// A process that has just started is not listed as an application yet, so the request waits for it.
    private func quitApplication(attempts: Int) {
        guard process.isRunning else { return }
        if let application = NSRunningApplication(processIdentifier: process.processIdentifier) {
            application.terminate()
            return
        }
        guard attempts > 0 else {
            process.terminate()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.quitApplication(attempts: attempts - 1)
        }
    }
}

/// What a launch handed the game to: an application `open` started, or a process Nostalgia owns.
enum Launched: Sendable {
    case application(LaunchedEmulator)
    case process(EmulatorProcess)
}

/// The arguments and environment for a command-line emulator.
struct EmulatorCommand: Equatable, Sendable {
    var arguments: [String]
    var environment: [String: String] = [:]
}

enum Launcher {
    static func bootPath(for game: Game) -> String {
        guard game.system == .playstation2, game.url.pathExtension.lowercased() == "cue" else {
            return game.path
        }
        return CueSheet.primaryImage(forCue: game.path) ?? game.path
    }

    /// Nostalgia's own environment without what a debugger adds to it. Run from Xcode, Nostalgia carries Metal API
    /// validation and injected libraries, and an emulator that inherits them draws through Metal's slow debug device.
    static func emulatorEnvironment(_ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        base.filter { key, _ in !["MTL_", "METAL_", "DYLD_"].contains { key.hasPrefix($0) } }
    }

    static func arguments(for game: Game, display: LaunchDisplay = .window) -> [String] {
        let path = bootPath(for: game)
        switch game.emulator {
        case .duckstation, .pcsx2:
            var args: [String] = []
            if case .fullScreen = display { args.append("-fullscreen") }
            args.append(contentsOf: ["--", path])
            return args
        case .flycast:
            return [path]
        case .dolphin:
            // Full screen is Dolphin's own fullscreen of the render widget.
            // --batch keeps the main window, and its toolbar, off the display.
            if case .fullScreen = display {
                return ["--batch", "--exec=\(path)"]
            }
            return ["--exec=\(path)"]
        case .mupen64plus, .fbneo, .mesen, .blastem, .ymir, .mame:
            return commandLine(for: game, monitor: nil).arguments
        }
    }

    /// The arguments and environment for an emulator Nostalgia runs as a child process.
    /// Every command-line emulator reads the pads through SDL. It does not become the active app,
    /// and on macOS the pads in Switch mode only reach the active app unless SDL is told to take
    /// background events. Full screen puts the window at the monitor's top-left corner with
    /// SDL_VIDEO_WINDOW_POS, and the fullscreen window stays on that monitor.
    /// Mesen reads the pads through Apple's GameController framework and becomes the active app
    /// by itself. Its window is placed in its own settings; see `DisplayConfig`.
    /// Ymir reads the pads through SDL but keeps its full screen monitor in its own settings too.
    /// MAME picks the monitor itself, by its number.
    static func commandLine(for game: Game, monitor: MonitorFrame?) -> EmulatorCommand {
        let path = bootPath(for: game)
        let background = ["SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS": "1"]
        switch game.emulator {
        case .mesen:
            return EmulatorCommand(arguments: monitor == nil ? [path] : ["--fullscreen", path])
        case .ymir:
            // -u keeps the profile in Application Support. Without it, the first start asks where the profile goes.
            return EmulatorCommand(arguments: monitor == nil ? ["-u", path] : ["-u", "-f", path], environment: background)
        case .mame:
            return mameCommand(for: game, monitor: monitor)
        default:
            break
        }
        var environment = background
        if let monitor {
            environment["SDL_VIDEO_WINDOW_POS"] = "\(monitor.screenX),\(monitor.screenY)"
        }
        switch game.emulator {
        case .fbneo:
            // FinalBurn Neo takes the set name and finds the archive in its own ROM folders.
            // -joy is not saved; -fullscreen turns off saving fbneo.ini for that run.
            let set = game.url.deletingPathExtension().lastPathComponent
            return EmulatorCommand(
                arguments: monitor == nil ? ["-joy", set] : ["-joy", "-fullscreen", set],
                environment: environment
            )
        case .blastem:
            // -f flips the fullscreen setting in blastem.cfg, which is off.
            return EmulatorCommand(arguments: monitor == nil ? [path] : ["-f", path], environment: environment)
        default:
            // Mupen64Plus saves --windowed, --fullscreen, and --resolution into its own config,
            // so every launch passes all three. A window is always 640 by 480, and full screen
            // asks for the monitor's own size.
            guard let monitor else {
                return EmulatorCommand(arguments: ["--windowed", "--resolution", "640x480", path], environment: environment)
            }
            return EmulatorCommand(
                arguments: ["--fullscreen", "--resolution", "\(monitor.width)x\(monitor.height)", path],
                environment: environment
            )
        }
    }

    /// MAME takes the set name and looks for it in the game's own folder, which `-rompath` puts in place of the folders
    /// in mame.ini; a parent set and a BIOS set sit in the same folder. Nothing on the command line is saved.
    /// `-window` and `-nowindow` override `window` in mame.ini. Full screen names the monitor with `-screen`: MAME numbers
    /// the displays from `screen0`, the one with the menu bar, in the order Nostalgia numbers them from 1. Without
    /// SDL's fullscreen Spaces the window covers that monitor, notch area included, with no Space to switch to.
    /// `-skip_gameinfo` leaves out the information screen, which waits for a key before the game and the stop script run.
    static func mameCommand(for game: Game, monitor: MonitorFrame?) -> EmulatorCommand {
        let set = game.url.deletingPathExtension().lastPathComponent
        var arguments = [
            "-skip_gameinfo",
            "-autoboot_script", MameStop.script.path,
            "-rompath", game.url.deletingLastPathComponent().path,
        ]
        var environment = [
            "SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS": "1",
            "NOSTALGIA_STOP_FILE": MameStop.file.path,
        ]
        if let monitor {
            arguments += ["-nowindow", "-screen", "screen\(monitor.number - 1)"]
            environment["SDL_VIDEO_MAC_FULLSCREEN_SPACES"] = "0"
        } else {
            arguments.append("-window")
        }
        return EmulatorCommand(arguments: arguments + [set], environment: environment)
    }

    static func openArguments(appPath: String, game: Game, display: LaunchDisplay = .window) -> [String] {
        // Flycast on macOS discards argv and only loads documents delivered through openFile:.
        if game.emulator == .flycast {
            return ["-a", appPath, bootPath(for: game)]
        }
        return ["-a", appPath, "--args"] + arguments(for: game, display: display)
    }

    /// Starts the game. An application goes through `open`, which returns once it has handed the game off.
    /// A command-line emulator, or the bundle executable of Mesen or Ymir, runs as a child process, and `onExit` gets
    /// its status and last output when it ends.
    static func launch(
        appPath: String?,
        game: Game,
        display: LaunchDisplay = .window,
        monitor: MonitorFrame? = nil,
        onExit: @escaping @Sendable (EmulatorProcess, Int32) -> Void = { _, _ in }
    ) throws -> Launched {
        let emulator = game.emulator
        guard let appPath, !appPath.isEmpty, FileManager.default.fileExists(atPath: appPath) else {
            throw LaunchError.missingApp(emulator)
        }
        let resolved = monitor == nil && display.monitorNumber != nil ? LaunchDisplay.window : display
        DisplayConfig.apply(emulator: emulator, display: resolved, monitor: monitor)
        if emulator == .mame { MameStop.prepare() }
        if emulator.runsAsChildProcess {
            let executable = emulator.isCommandLine
                ? appPath
                : Bundle(url: URL(fileURLWithPath: appPath))?.executableURL?.path
            guard let executable, FileManager.default.isExecutableFile(atPath: executable) else {
                throw LaunchError.missingApp(emulator)
            }
            return try run(executable, commandLine(for: game, monitor: resolved == .window ? nil : monitor), emulator: emulator, onExit: onExit)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = openArguments(appPath: appPath, game: game, display: resolved)
        process.environment = emulatorEnvironment()
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            throw LaunchError.failed(String(data: data, encoding: .utf8) ?? "")
        }
        return .application(LaunchedEmulator(appPath: appPath))
    }

    private static func run(
        _ executable: String,
        _ command: EmulatorCommand,
        emulator: Emulator,
        onExit: @escaping @Sendable (EmulatorProcess, Int32) -> Void
    ) throws -> Launched {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = command.arguments
        process.environment = emulatorEnvironment().merging(command.environment) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        let handle = EmulatorProcess(emulator: emulator, process: process)
        let reader = output.fileHandleForReading
        reader.readabilityHandler = { file in
            let data = file.availableData
            if data.isEmpty {
                file.readabilityHandler = nil
            } else {
                handle.append(data)
            }
        }
        process.terminationHandler = { finished in
            reader.readabilityHandler = nil
            if let rest = try? reader.readToEnd(), !rest.isEmpty {
                handle.append(rest)
            }
            handle.finish(finished.terminationStatus)
            onExit(handle, finished.terminationStatus)
        }
        try process.run()
        return .process(handle)
    }
}

/// MAME ignores SIGTERM, SIGINT, and a request to quit as an application. It runs a Lua script at start instead,
/// which looks for the stop file every quarter of a second of frames and, when it is there, removes it and ends the
/// game as the Exit key would: the NVRAM and the settings are written and MAME exits 0. Only one game runs at a time,
/// so one stop file serves every launch.
enum MameStop {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Nostalgia/MAME")
    }

    static var script: URL { folder.appending(path: "stop.lua") }
    static var file: URL { folder.appending(path: "stop") }

    static let source = """
    -- Written by Nostalgia. Ends the game when Nostalgia's Stop creates the stop file.
    local path = os.getenv("NOSTALGIA_STOP_FILE")
    if path then
        local frames = 0
        nostalgia_stop = emu.add_machine_frame_notifier(function()
            frames = frames + 1
            if frames % 15 ~= 0 then return end
            local file = io.open(path, "r")
            if file then
                file:close()
                os.remove(path)
                manager.machine:exit()
            end
        end)
    end

    """

    /// Writes the script when it is missing or different, and removes a stop file left from an earlier launch.
    static func prepare() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if (try? String(contentsOf: script, encoding: .utf8)) != source {
            try? source.write(to: script, atomically: true, encoding: .utf8)
        }
        try? FileManager.default.removeItem(at: file)
    }

    static func request() {
        FileManager.default.createFile(atPath: file.path, contents: Data())
    }
}

enum DisplayConfig {
    static func apply(
        emulator: Emulator,
        display: LaunchDisplay,
        monitor: MonitorFrame?,
        supportRoot: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library")
            .appendingPathComponent("Application Support")
    ) {
        let fullScreen = monitor != nil && display.monitorNumber != nil
        let placed = fullScreen ? monitor : nil
        switch emulator {
        case .duckstation:
            rewrite("DuckStation", "settings.ini", supportRoot: supportRoot) { text in
                // The window origin lives in UI. Main only records StartFullscreen.
                var text = removeKeys(
                    ["MainWindowX", "MainWindowY", "MainWindowMaximized"],
                    in: text,
                    section: "Main"
                )
                text = setValues(in: text, section: "Main", values: [
                    "StartFullscreen": fullScreen ? "true" : "false",
                ])
                if let placed {
                    let parsed = INIFile.parse(text)
                    let width = Int(parsed.values(section: "UI", key: "MainWindowWidth").first ?? "") ?? 960
                    let height = Int(parsed.values(section: "UI", key: "MainWindowHeight").first ?? "") ?? 720
                    text = setValues(in: text, section: "UI", values: [
                        "MainWindowX": String(placed.originX),
                        "MainWindowY": String(placed.originY),
                        "MainWindowMaximized": "false",
                        "MainWindowWidth": String(min(max(width, 320), max(320, placed.width - 96))),
                        "MainWindowHeight": String(min(max(height, 240), max(240, placed.height - 160))),
                    ])
                }
                return text
            }
        case .pcsx2:
            rewrite("PCSX2", "inis", "PCSX2.ini", supportRoot: supportRoot) { text in
                var values = ["StartFullscreen": fullScreen ? "true" : "false"]
                if let current = INIFile.parse(text).values(section: "UI", key: "MainWindowGeometry").first,
                   let geometry = placeGeometry(current, on: placed, fullScreen: fullScreen) {
                    values["MainWindowGeometry"] = geometry
                }
                return setValues(in: text, section: "UI", values: values)
            }
        case .flycast:
            rewrite("Flycast", "emu.cfg", supportRoot: supportRoot) { text in
                var values = ["fullscreen": fullScreen ? "yes" : "no"]
                if let placed {
                    values["left"] = String(placed.originX)
                    values["top"] = String(placed.originY)
                    values["maximized"] = "no"
                    values["width"] = String(min(960, max(320, placed.width - 96)))
                    values["height"] = String(min(720, max(240, placed.height - 160)))
                }
                return setValues(in: text, section: "window", values: values)
            }
        case .dolphin:
            // Full screen restores a 640 by 480 render widget on the chosen monitor,
            // then Dolphin's own Fullscreen flag fills that monitor with the game.
            rewrite("Dolphin", "Config", "Dolphin.ini", supportRoot: supportRoot) { text in
                setValues(in: text, section: "Display", values: [
                    "Fullscreen": fullScreen ? "True" : "False",
                    "RenderToMain": fullScreen ? "False" : "True",
                ])
            }
            rewrite("Dolphin", "Config", "Qt.ini", supportRoot: supportRoot) { text in
                var text = text
                for section in ["mainwindow", "renderwidget"] {
                    guard let current = INIFile.parse(text).values(section: section, key: "geometry").first else { continue }
                    guard let geometry = placeGeometry(
                        current,
                        on: placed,
                        fullScreen: false,
                        size: placed == nil ? nil : (width: 640, height: 480)
                    ) else { continue }
                    text = setValues(in: text, section: section, values: ["geometry": geometry])
                }
                return text
            }
        case .mesen:
            // Full screen opens on the monitor that holds the restored window, so the window is moved
            // there first. A window keeps the last place. SingleInstance would hand the game to a Mesen
            // that is already open and end the process Nostalgia started.
            rewriteJSON("Mesen2", "settings.json", supportRoot: supportRoot) { settings in
                var preferences = settings["Preferences"] as? [String: Any] ?? [:]
                preferences["SingleInstance"] = false
                settings["Preferences"] = preferences
                if let placed {
                    var window = settings["MainWindow"] as? [String: Any] ?? [:]
                    window["WindowLocation"] = ["X": placed.originX, "Y": placed.originY]
                    settings["MainWindow"] = window
                }
            }
        case .ymir:
            // -f turns full screen on and is then saved, so a window launch turns it off again.
            // Ymir finds the full screen display by its name and its top-left corner.
            rewrite("StrikerX3", "Ymir", "Ymir.toml", supportRoot: supportRoot) { text in
                var text = setValues(in: text, section: "Video", values: ["FullScreen": fullScreen ? "true" : "false"])
                if let placed {
                    text = setValues(in: text, section: "Video.FullScreenDisplay", values: [
                        "Name": tomlString(placed.name),
                        "X": String(placed.screenX),
                        "Y": String(placed.screenY),
                    ])
                }
                return text
            }
        case .mupen64plus, .fbneo, .blastem, .mame:
            // Passed on the command line instead. See `Launcher.commandLine(for:monitor:)`.
            break
        }
    }

    /// Mesen writes its settings as JSON with a byte order mark. Keys keep their values; their order is not kept.
    static func rewriteJSON(
        _ parts: String...,
        supportRoot: URL,
        _ transform: (inout [String: Any]) -> Void
    ) {
        let url = parts.reduce(supportRoot) { $0.appendingPathComponent($1) }
        guard var data = try? Data(contentsOf: url) else { return }
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { data.removeFirst(3) }
        guard var settings = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        let original = settings as NSDictionary
        transform(&settings)
        guard !(settings as NSDictionary).isEqual(original),
              let updated = try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted]) else { return }
        try? updated.write(to: url, options: .atomic)
    }

    static func tomlString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    static func setValues(in text: String, section: String, values: [String: String]) -> String {
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        let ended = text.hasSuffix("\n")
        var lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        func headerName(_ line: String) -> String? {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 3 else { return nil }
            return String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }

        var start: Int?
        var end: Int?
        for index in lines.indices {
            guard let name = headerName(lines[index]) else { continue }
            if start != nil, end == nil {
                end = index
                break
            }
            if start == nil, name.caseInsensitiveCompare(section) == .orderedSame {
                start = index + 1
            }
        }
        if start != nil, end == nil { end = lines.count }

        if let start, let end {
            var replaced = Set<String>()
            for index in start..<end {
                let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
                guard let separator = trimmed.firstIndex(of: "=") else { continue }
                let fileKey = trimmed[..<separator].trimmingCharacters(in: .whitespaces)
                guard let key = values.keys.first(where: { $0.caseInsensitiveCompare(fileKey) == .orderedSame }),
                      let value = values[key] else { continue }
                lines[index] = "\(fileKey) = \(value)"
                replaced.insert(key)
            }
            let missing = values.keys.filter { !replaced.contains($0) }.sorted()
            lines.insert(contentsOf: missing.compactMap { key in values[key].map { "\(key) = \($0)" } }, at: end)
        } else {
            if lines.last?.isEmpty == false { lines.append("") }
            lines.append("[\(section)]")
            for key in values.keys.sorted() {
                if let value = values[key] { lines.append("\(key) = \(value)") }
            }
        }

        var result = lines.joined(separator: newline)
        if ended, !result.hasSuffix(newline) { result += newline }
        return result
    }

    static func removeKeys(_ keys: [String], in text: String, section: String) -> String {
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        let ended = text.hasSuffix("\n")
        var lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var inside = false
        lines.removeAll { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 3 {
                let name = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                inside = name.caseInsensitiveCompare(section) == .orderedSame
                return false
            }
            guard inside, let separator = trimmed.firstIndex(of: "=") else { return false }
            let key = trimmed[..<separator].trimmingCharacters(in: .whitespaces)
            return keys.contains { $0.caseInsensitiveCompare(key) == .orderedSame }
        }
        var result = lines.joined(separator: newline)
        if ended, !result.hasSuffix(newline) { result += newline }
        return result
    }

    static func placeGeometry(
        _ stored: String,
        on monitor: MonitorFrame?,
        fullScreen: Bool,
        size: (width: Int, height: Int)? = nil
    ) -> String? {
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        let quoted = trimmed.count >= 2 && trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")
        let body = quoted ? String(trimmed.dropFirst().dropLast()) : trimmed
        let data: Data
        let byteArray: Bool
        if body.hasPrefix("@ByteArray("), body.hasSuffix(")") {
            let inner = String(body.dropFirst("@ByteArray(".count).dropLast())
            data = QtByteArray.unescape(inner)
            byteArray = true
        } else if let decoded = Data(base64Encoded: body) {
            data = decoded
            byteArray = false
        } else {
            return nil
        }
        guard var geometry = QtWindowGeometry(data: data) else { return nil }
        geometry.place(on: monitor, fullScreen: fullScreen, size: size)
        let encoded = geometry.encoded()
        let value = byteArray
            ? "@ByteArray(\(QtByteArray.escape(encoded)))"
            : encoded.base64EncodedString()
        return quoted ? "\"\(value)\"" : value
    }

    private static func rewrite(
        _ parts: String...,
        supportRoot: URL,
        _ transform: (String) -> String
    ) {
        let url = parts.reduce(supportRoot) { $0.appendingPathComponent($1) }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let updated = transform(text)
        guard updated != text else { return }
        try? updated.write(to: url, atomically: true, encoding: .utf8)
    }
}

enum QtByteArray {
    static func unescape(_ source: String) -> Data {
        var bytes: [UInt8] = []
        var index = source.startIndex
        while index < source.endIndex {
            if source[index] != "\\" {
                if let ascii = source[index].asciiValue {
                    bytes.append(ascii)
                }
                index = source.index(after: index)
                continue
            }
            let mark = source.index(after: index)
            if mark == source.endIndex { break }
            let escaped = source[mark]
            if escaped == "x" {
                var value = 0
                var cursor = source.index(after: mark)
                var digits = 0
                while digits < 2, cursor < source.endIndex, let hex = hexDigit(source[cursor]) {
                    value = (value << 4) + hex
                    cursor = source.index(after: cursor)
                    digits += 1
                }
                if digits > 0 { bytes.append(UInt8(value)) }
                index = digits > 0 ? cursor : source.index(after: mark)
                continue
            }
            if let octal = octalDigit(escaped) {
                var value = octal
                var cursor = source.index(after: mark)
                var count = 1
                while count < 3, cursor < source.endIndex, let more = octalDigit(source[cursor]) {
                    value = value * 8 + more
                    cursor = source.index(after: cursor)
                    count += 1
                }
                bytes.append(UInt8(value))
                index = cursor
                continue
            }
            let simple: UInt8?
            switch escaped {
            case "a": simple = 0x07
            case "b": simple = 0x08
            case "f": simple = 0x0C
            case "n": simple = 0x0A
            case "r": simple = 0x0D
            case "t": simple = 0x09
            case "v": simple = 0x0B
            case "\"", "'", "\\", "?": simple = escaped.asciiValue
            default: simple = nil
            }
            if let simple { bytes.append(simple) }
            index = source.index(after: mark)
        }
        return Data(bytes)
    }

    static func escape(_ data: Data) -> String {
        data.map { String(format: "\\x%02x", $0) }.joined()
    }

    private static func hexDigit(_ character: Character) -> Int? {
        guard let ascii = character.asciiValue else { return nil }
        switch ascii {
        case 48...57: return Int(ascii - 48)
        case 65...70: return Int(ascii - 55)
        case 97...102: return Int(ascii - 87)
        default: return nil
        }
    }

    private static func octalDigit(_ character: Character) -> Int? {
        guard let ascii = character.asciiValue, (48...55).contains(ascii) else { return nil }
        return Int(ascii - 48)
    }
}

struct QtWindowGeometry: Equatable {
    struct Rect: Equatable {
        var x: Int32
        var y: Int32
        var width: Int32
        var height: Int32
    }

    var frame: Rect
    var normal: Rect
    var screenNumber: Int32
    var maximized: UInt8
    var fullScreen: UInt8
    var screenWidth: Int32
    var geometry: Rect

    init(
        frame: Rect,
        normal: Rect,
        screenNumber: Int32,
        maximized: UInt8,
        fullScreen: UInt8,
        screenWidth: Int32,
        geometry: Rect
    ) {
        self.frame = frame
        self.normal = normal
        self.screenNumber = screenNumber
        self.maximized = maximized
        self.fullScreen = fullScreen
        self.screenWidth = screenWidth
        self.geometry = geometry
    }

    init?(data: Data) {
        guard data.count >= 66 else { return nil }
        var cursor = 0
        func int32() -> Int32 {
            let value = data.subdata(in: cursor..<cursor + 4).withUnsafeBytes {
                Int32(bigEndian: $0.loadUnaligned(as: Int32.self))
            }
            cursor += 4
            return value
        }
        func byte() -> UInt8 {
            let value = data[cursor]
            cursor += 1
            return value
        }
        func rect() -> Rect {
            let x = int32()
            let y = int32()
            let right = int32()
            let bottom = int32()
            return Rect(x: x, y: y, width: right - x + 1, height: bottom - y + 1)
        }
        guard int32() == 0x1D9D0CB, int32() >> 16 == 3 else { return nil }
        frame = rect()
        normal = rect()
        screenNumber = int32()
        maximized = byte()
        fullScreen = byte()
        screenWidth = int32()
        geometry = rect()
    }

    func encoded() -> Data {
        var data = Data()
        func int32(_ value: Int32) {
            var big = value.bigEndian
            withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
        }
        func rect(_ rect: Rect) {
            // QRect is stored as left, top, right, bottom. Right and bottom are inclusive.
            int32(rect.x)
            int32(rect.y)
            int32(rect.x + rect.width - 1)
            int32(rect.y + rect.height - 1)
        }
        int32(0x1D9D0CB)
        int32(Int32(3 << 16))
        rect(frame)
        rect(normal)
        int32(screenNumber)
        data.append(maximized)
        data.append(fullScreen)
        int32(screenWidth)
        rect(geometry)
        return data
    }

    mutating func place(
        on monitor: MonitorFrame?,
        fullScreen: Bool,
        size: (width: Int, height: Int)? = nil
    ) {
        if let monitor {
            frame = moved(frame, to: monitor, size: size)
            normal = moved(normal, to: monitor, size: size)
            geometry = moved(geometry, to: monitor, size: size)
            screenNumber = Int32(monitor.number - 1)
            screenWidth = Int32(monitor.width)
            maximized = 0
        }
        self.fullScreen = fullScreen ? 1 : 0
    }

    private func moved(
        _ rect: Rect,
        to monitor: MonitorFrame,
        size: (width: Int, height: Int)?
    ) -> Rect {
        var rect = rect
        rect.x = Int32(monitor.originX)
        rect.y = Int32(monitor.originY)
        if let size {
            rect.width = Int32(min(max(size.width, 1), monitor.width))
            rect.height = Int32(min(max(size.height, 1), monitor.height))
            return rect
        }
        let maxWidth = Int32(max(320, monitor.width - 96))
        let maxHeight = Int32(max(240, monitor.height - 160))
        if rect.width <= 0 || rect.width > maxWidth { rect.width = min(Int32(960), maxWidth) }
        if rect.height <= 0 || rect.height > maxHeight { rect.height = min(Int32(720), maxHeight) }
        return rect
    }
}
