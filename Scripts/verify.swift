import Foundation

@main
struct Verify {
    static func main() {
        run()
    }
}

private func run() {
let settings = ConfigImport.load()
let games = Scanner.scan(folders: settings.folders)

var counts: [String: Int] = [:]
var failed = false
for game in games {
    counts[game.system.rawValue, default: 0] += 1
    let ext = URL(fileURLWithPath: game.path).pathExtension.lowercased()
    if ext == "bin" || ext == "raw" {
        fputs("indexed track: \(ext)\n", stderr)
        failed = true
    }
}

let expected = [
    "playstation": 9,
    "playstation2": 2,
    "dreamcast": 3,
    "gamecube": 3,
    "wii": 0,
]
for (key, value) in expected {
    let got = counts[key, default: 0]
    print("\(key)=\(got)")
    if got != value {
        fputs("count \(key): expected \(value), found \(got)\n", stderr)
        failed = true
    }
}
print("total=\(games.count)")
if games.count != 17 {
    fputs("total: expected 17 (9+2+3+3), found \(games.count)\n", stderr)
    failed = true
}

let wiiFolders = settings.folders.filter { $0.system == .wii }
if !wiiFolders.contains(where: { URL(fileURLWithPath: $0.path).lastPathComponent == "Wii" }) {
    fputs("missing Wii folder\n", stderr)
    failed = true
}

for game in games where game.system == .playstation2 {
    let boot = Launcher.bootPath(for: game)
    if URL(fileURLWithPath: boot).pathExtension.lowercased() != "bin" {
        fputs("PS2 does not boot from the bin\n", stderr)
        failed = true
    }
}

func expect(_ system: GameSystem, path: String, arguments: [String], open: [String]) {
    let game = Game(path: path, title: "Game", system: system)
    let got = Launcher.arguments(for: game)
    let openArgs = Launcher.openArguments(appPath: "/Applications/Test.app", game: game)
    if got != arguments || openArgs != open {
        fputs("args \(system.rawValue): \(openArgs)\n", stderr)
        failed = true
    }
    let forbidden = ["-fullscreen", "-nofullscreen", "-nogui", "-n"]
    if openArgs.contains(where: { forbidden.contains($0) }) {
        fputs("unexpected override: \(openArgs)\n", stderr)
        failed = true
    }
    let wantsBatch = system == .gamecube || system == .wii
    if openArgs.contains("--batch") != wantsBatch {
        fputs("unexpected batch flag: \(openArgs)\n", stderr)
        failed = true
    }
}

expect(
    .playstation,
    path: "/Games/A.cue",
    arguments: ["--", "/Games/A.cue"],
    open: ["-a", "/Applications/Test.app", "--args", "--", "/Games/A.cue"]
)
expect(
    .playstation2,
    path: "/Games/B.iso",
    arguments: ["--", "/Games/B.iso"],
    open: ["-a", "/Applications/Test.app", "--args", "--", "/Games/B.iso"]
)
expect(
    .dreamcast,
    path: "/Games/C.cdi",
    arguments: ["/Games/C.cdi"],
    open: ["-a", "/Applications/Test.app", "/Games/C.cdi"]
)
expect(
    .gamecube,
    path: "/Games/D.rvz",
    arguments: ["--batch", "--exec=/Games/D.rvz"],
    open: ["-a", "/Applications/Test.app", "--args", "--batch", "--exec=/Games/D.rvz"]
)
expect(
    .wii,
    path: "/Games/E.iso",
    arguments: ["--batch", "--exec=/Games/E.iso"],
    open: ["-a", "/Applications/Test.app", "--args", "--batch", "--exec=/Games/E.iso"]
)

let cueDir = FileManager.default.temporaryDirectory.appendingPathComponent("nostalgia-cue-\(UUID().uuidString)", isDirectory: true)
do {
    try FileManager.default.createDirectory(at: cueDir, withIntermediateDirectories: true)
    let binURL = cueDir.appendingPathComponent("Game.bin")
    FileManager.default.createFile(atPath: binURL.path, contents: Data())
    let cueURL = cueDir.appendingPathComponent("Game.cue")
    try "FILE \"Game.bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n".write(to: cueURL, atomically: true, encoding: .utf8)
    let cueGame = Game(path: cueURL.path, title: "Game", system: .playstation2)
    let cueArgs = Launcher.arguments(for: cueGame)
    if cueArgs != ["--", binURL.path] {
        fputs("PS2 cue does not point at the bin: \(cueArgs)\n", stderr)
        failed = true
    }
} catch {
    fputs("test cue: \(error)\n", stderr)
    failed = true
}
try? FileManager.default.removeItem(at: cueDir)

if failed {
    exit(1)
}
}
