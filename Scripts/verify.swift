import Foundation

@main
struct Verify {
    static func main() {
        run()
    }
}

private func run() {
var settings = ConfigImport.load()
var failed = false
// Mupen64Plus, Mesen, BlastEm, and Ymir name no game folder; NOSTALGIA_ROMS holds the ones added by hand,
// one subfolder per system.
guard let roms = ProcessInfo.processInfo.environment["NOSTALGIA_ROMS"] else {
    fputs("set NOSTALGIA_ROMS to the folder that holds the hand-added game folders\n", stderr)
    exit(1)
}
let handAdded = URL(fileURLWithPath: (roms as NSString).expandingTildeInPath)
for (system, name) in [
    (GameSystem.nintendo64, "Nintendo 64"), (.nes, "Nintendo (NES)"), (.snes, "Super Nintendo (SNES)"),
    (.masterSystem, "Sega Master System"), (.megaDrive, "Sega Mega Drive"), (.saturn, "Sega Saturn"),
] {
    settings.folders.append(SourceFolder(system: system, path: handAdded.appending(path: name).path))
}
let games = Scanner.scan(folders: settings.folders)

var counts: [String: Int] = [:]
for game in games {
    counts[game.system.rawValue, default: 0] += 1
    let ext = URL(fileURLWithPath: game.path).pathExtension.lowercased()
    // A Mega Drive .bin is the cartridge itself, not a track of a disc.
    if game.system != .megaDrive, ext == "bin" || ext == "raw" {
        fputs("indexed track: \(ext)\n", stderr)
        failed = true
    }
}

let expected = [
    "playstation": 9,
    "playstation2": 2,
    "dreamcast": 3,
    "nintendo64": 2,
    "gamecube": 3,
    "wii": 0,
    "arcade": 6,
    "nes": 18,
    "snes": 7,
    "masterSystem": 5,
    "megaDrive": 12,
    "saturn": 7,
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
if games.count != 74 {
    fputs("total: expected 74 (9+2+3+2+3+6+18+7+5+12+7), found \(games.count)\n", stderr)
    failed = true
}

// A game dropped on the window is recognised from its file alone, with one system and the emulator of its folder.
for game in games {
    let match = RomIdentifier.identify(dropped: [game.url]).first
    if match?.systems != [game.system] || (game.emulator == .fbneo && match?.emulator != .fbneo) {
        fputs("recognised \(game.path) as \(match?.systems ?? [])\n", stderr)
        failed = true
    }
}
let dropped = RomIdentifier.identify(dropped: settings.folders.map { URL(fileURLWithPath: $0.path) })
let droppedGames = Set(dropped.map(\.url.standardizedFileURL.path))
for game in games where !droppedGames.contains(game.url.standardizedFileURL.path) {
    fputs("not recognised in its folder: \(game.path)\n", stderr)
    failed = true
}

// A dropped game goes in its system's folder: one file as it is, a disc with tracks or a Saturn disc in a folder of
// its own. Nothing is overwritten, and a game already in the folder stays where it is.
let dropRoot = FileManager.default.temporaryDirectory.appending(path: "nostalgia-verify-drop")
try? FileManager.default.removeItem(at: dropRoot)
let dropIn = dropRoot.appending(path: "in"), dropOut = dropRoot.appending(path: "out")
try? FileManager.default.createDirectory(at: dropIn.appending(path: "Disc"), withIntermediateDirectories: true)
try? FileManager.default.createDirectory(at: dropOut, withIntermediateDirectories: true)
func dropFile(_ path: String, _ text: String = "") -> URL {
    let url = dropIn.appending(path: path)
    FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8))
    return url
}
let cart = dropFile("Game.nes")
let cue = dropFile("Disc/Game.cue", "FILE \"Game (Track 1).bin\" BINARY\n  TRACK 01 MODE2/2352\n")
let track = dropFile("Disc/Game (Track 1).bin")
let dropFolders = [SourceFolder(system: .nes, path: dropOut.path), SourceFolder(system: .playstation, path: dropOut.path)]
let cartPlaced = DropImport.place(RomMatch(url: cart, systems: [.nes], files: [cart]), system: .nes, in: dropOut)
let discPlaced = DropImport.place(RomMatch(url: cue, systems: [.playstation], files: [cue, track]), system: .playstation, in: dropOut)
let again = dropFile("Game.nes")
let taken = DropImport.place(RomMatch(url: again, systems: [.nes], files: [again]), system: .nes, in: dropOut)
let inside = DropImport.place(RomMatch(url: dropOut.appending(path: "Game.nes"), systems: [.nes], files: []), system: .nes, in: dropOut)
if cartPlaced != .placed(dropOut.appending(path: "Game.nes"))
    || discPlaced != .placed(dropOut.appending(path: "Game/Game.cue"))
    || !FileManager.default.fileExists(atPath: dropOut.appending(path: "Game/Game (Track 1).bin").path)
    || FileManager.default.fileExists(atPath: track.path)
    || taken != .taken("Game.nes") || !FileManager.default.fileExists(atPath: again.path)
    || inside != .alreadyThere
    || DropImport.folder(for: .nes, emulator: nil, in: dropFolders) != dropFolders[0]
    || DropImport.folder(for: .saturn, emulator: nil, in: dropFolders) != nil {
    fputs("drop: \(cartPlaced) \(discPlaced) \(taken) \(inside)\n", stderr)
    failed = true
}
try? FileManager.default.removeItem(at: dropRoot)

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
    if openArgs.contains("--batch") {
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
    arguments: ["--exec=/Games/D.rvz"],
    open: ["-a", "/Applications/Test.app", "--args", "--exec=/Games/D.rvz"]
)
expect(
    .wii,
    path: "/Games/E.iso",
    arguments: ["--exec=/Games/E.iso"],
    open: ["-a", "/Applications/Test.app", "--args", "--exec=/Games/E.iso"]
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

let fullScreen = LaunchDisplay.fullScreen(monitor: 2)
let playstation = Game(path: "/Games/A.cue", title: "Game", system: .playstation)
if Launcher.arguments(for: playstation, display: fullScreen) != ["-fullscreen", "--", "/Games/A.cue"] {
    fputs("fullscreen args\n", stderr)
    failed = true
}
let dolphin = Game(path: "/Games/D.rvz", title: "Game", system: .gamecube)
let dolphinOpen = Launcher.openArguments(appPath: "/Applications/Test.app", game: dolphin, display: fullScreen)
if dolphinOpen != ["-a", "/Applications/Test.app", "--args", "--batch", "--exec=/Games/D.rvz"]
    || dolphinOpen.contains("-fullscreen") || dolphinOpen.contains("-nofullscreen") || dolphinOpen.contains("-nogui") || dolphinOpen.contains("-n") {
    fputs("dolphin fullscreen flag: \(dolphinOpen)\n", stderr)
    failed = true
}
let flycast = Game(path: "/Games/C.cdi", title: "Game", system: .dreamcast)
let flycastOpen = Launcher.openArguments(appPath: "/Applications/Test.app", game: flycast, display: fullScreen)
if flycastOpen != ["-a", "/Applications/Test.app", "/Games/C.cdi"] {
    fputs("flycast fullscreen args: \(flycastOpen)\n", stderr)
    failed = true
}

// Mupen64Plus saves these flags into its config, so a window launch has to pass all of them again.
let n64 = Game(path: "/Games/F.z64", title: "Game", system: .nintendo64)
let n64Window = Launcher.commandLine(for: n64, monitor: nil)
let background = ["SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS": "1"]
if n64Window != EmulatorCommand(arguments: ["--windowed", "--resolution", "640x480", "/Games/F.z64"], environment: background) {
    fputs("mupen64plus window: \(n64Window)\n", stderr)
    failed = true
}
let dell = MonitorFrame(number: 2, originX: -2512, originY: -98, width: 2560, height: 1440, screenX: -2560, screenY: -146)
let n64Full = Launcher.commandLine(for: n64, monitor: dell)
if n64Full != EmulatorCommand(
    arguments: ["--fullscreen", "--resolution", "2560x1440", "/Games/F.z64"],
    environment: background.merging(["SDL_VIDEO_WINDOW_POS": "-2560,-146"]) { $1 }
) {
    fputs("mupen64plus full screen: \(n64Full)\n", stderr)
    failed = true
}
let pluginFlags = ["--gfx", "--audio", "--input", "--rsp"]
if (n64Window.arguments + n64Full.arguments).contains(where: { pluginFlags.contains($0) }) {
    fputs("mupen64plus plugin flag would be saved into its config\n", stderr)
    failed = true
}
// A Nostalgia run from Xcode must not pass Metal validation or injected libraries on to an emulator.
let debugged = ["HOME": "/Users/test", "MTL_DEBUG_LAYER": "1", "METAL_DEVICE_WRAPPER_TYPE": "1", "DYLD_INSERT_LIBRARIES": "/x.dylib"]
if Launcher.emulatorEnvironment(debugged) != ["HOME": "/Users/test"] {
    fputs("emulator environment: \(Launcher.emulatorEnvironment(debugged))\n", stderr)
    failed = true
}
// FinalBurn Neo takes the set name, not the path, and finds it in its own ROM folders.
let arcadeGame = Game(path: "/Games/Arcade/somegame.zip", title: "Some Game", system: .arcade)
if Launcher.commandLine(for: arcadeGame, monitor: nil) != EmulatorCommand(arguments: ["-joy", "somegame"], environment: background) {
    fputs("fbneo window: \(Launcher.commandLine(for: arcadeGame, monitor: nil))\n", stderr)
    failed = true
}
if Launcher.commandLine(for: arcadeGame, monitor: dell) != EmulatorCommand(
    arguments: ["-joy", "-fullscreen", "somegame"],
    environment: background.merging(["SDL_VIDEO_WINDOW_POS": "-2560,-146"]) { $1 }
) {
    fputs("fbneo full screen: \(Launcher.commandLine(for: arcadeGame, monitor: dell))\n", stderr)
    failed = true
}

var parsedSets: [String: ArcadeSet] = [:]
ArcadeList.parse("""
\t<game isbios="yes" name="neogeo" sourcefile="neogeo/d_neogeo.cpp">
\t\t<description>Neo Geo</description>
\t</game>
\t<game name="twonames" romof="neogeo">
\t\t<description>First Name / Second-Name (Neo-Geo, ABC-083)</description>
\t\t<year>1994</year>
\t\t<manufacturer>Maker (Other license)</manufacturer>
\t</game>
\t<game name="ampersand">
\t\t<description>This &amp; That</description>
\t</game>
""", into: &parsedSets)
if parsedSets["neogeo"]?.isBIOS != true || parsedSets["twonames"]?.isBIOS != false
    || parsedSets["twonames"]?.year != 1994 || parsedSets["twonames"]?.manufacturer != "Maker (Other license)"
    || parsedSets["ampersand"]?.title != "This & That" {
    fputs("arcade list parse: \(parsedSets)\n", stderr)
    failed = true
}
let arcadeGames = games.filter { $0.system == .arcade }
if arcadeGames.contains(where: { $0.fileName == "neogeo.zip" }) {
    fputs("the Neo Geo BIOS is listed as a game\n", stderr)
    failed = true
}
// Every set has FinalBurn Neo's name. The title drops the cartridge codes; the cover is still looked up by the full name.
let neoGames = arcadeGames.filter { $0.emulator == .fbneo }
let neoSets = ArcadeList.shared
for game in neoGames {
    let name = neoSets[(game.fileName as NSString).deletingPathExtension]?.title
    if name == nil || game.coverTitle != name || game.title != ArcadeList.displayTitle(game.coverTitle) {
        fputs("arcade title of \(game.fileName): \(game.title) / \(game.coverTitle)\n", stderr)
        failed = true
    }
}
if !neoGames.contains(where: { $0.title != $0.coverTitle }) {
    fputs("no arcade title is shorter than its full name\n", stderr)
    failed = true
}
if ArcadeList.displayTitle("First Name / Second-Name (Neo-Geo, ABC-083)") != "First Name"
    || ArcadeList.displayTitle("First Name / Second Name / Third Name (ABC-004 ~ ABH-004)") != "First Name"
    || ArcadeList.displayTitle("Some Game") != "Some Game"
    || ArcadeList.displayTitle("(Prototype)") != "(Prototype)" {
    fputs("arcade display title\n", stderr)
    failed = true
}

if LibretroCovers.fileName("First Name / Second-Name (Neo-Geo, ABC-083)") != "First Name _ Second-Name (Neo-Geo, ABC-083).png"
    || LibretroCovers.fileName("Some Game - Subtitle/II") != "Some Game - Subtitle_II.png" {
    fputs("libretro file name\n", stderr)
    failed = true
}

// Mesen opens the path itself; the window is placed in its settings, not through SDL.
let nes = Game(path: "/Games/NES/Game (U) [!].nes", title: "Game", system: .nes)
if Launcher.commandLine(for: nes, monitor: nil) != EmulatorCommand(arguments: ["/Games/NES/Game (U) [!].nes"])
    || Launcher.commandLine(for: nes, monitor: dell) != EmulatorCommand(arguments: ["--fullscreen", "/Games/NES/Game (U) [!].nes"]) {
    fputs("mesen command line: \(Launcher.commandLine(for: nes, monitor: dell))\n", stderr)
    failed = true
}
if Set([GameSystem.nes, .snes, .masterSystem].map(\.emulator)) != [.mesen] {
    fputs("NES, SNES, and Master System do not start in Mesen\n", stderr)
    failed = true
}

// BlastEm takes the path; -f flips its fullscreen setting, and the local build reads SDL_VIDEO_WINDOW_POS.
let megaDrive = Game(path: "/Games/Mega Drive/Some Game.bin", title: "Some Game", system: .megaDrive)
if Launcher.commandLine(for: megaDrive, monitor: nil) != EmulatorCommand(arguments: [megaDrive.path], environment: background)
    || Launcher.commandLine(for: megaDrive, monitor: dell) != EmulatorCommand(
        arguments: ["-f", megaDrive.path],
        environment: background.merging(["SDL_VIDEO_WINDOW_POS": "-2560,-146"]) { $1 }
    ) {
    fputs("blastem command line: \(Launcher.commandLine(for: megaDrive, monitor: dell))\n", stderr)
    failed = true
}
// Ymir always gets -u, and opens the cue itself. Its full screen monitor is in Ymir.toml.
let saturn = Game(path: "/Games/Saturn/Some Game/Some Game.cue", title: "Some Game", system: .saturn)
if Launcher.commandLine(for: saturn, monitor: nil) != EmulatorCommand(arguments: ["-u", saturn.path], environment: background)
    || Launcher.commandLine(for: saturn, monitor: dell) != EmulatorCommand(arguments: ["-u", "-f", saturn.path], environment: background) {
    fputs("ymir command line: \(Launcher.commandLine(for: saturn, monitor: dell))\n", stderr)
    failed = true
}
if GameSystem.megaDrive.emulator != .blastem || GameSystem.saturn.emulator != .ymir {
    fputs("Mega Drive and Saturn emulators\n", stderr)
    failed = true
}

// MAME runs a set from the game's own folder, which is an Arcade folder of MAME's, not FinalBurn Neo's.
let mameGame = Game(path: "/Games/MAME/roms/somegame.zip", title: "Some Game", system: .arcade, emulator: .mame)
let mameBase = [
    "-skip_gameinfo",
    "-autoboot_script", MameStop.script.path,
    "-rompath", "/Games/MAME/roms",
]
let mameEnvironment = background.merging(["NOSTALGIA_STOP_FILE": MameStop.file.path]) { $1 }
if Launcher.commandLine(for: mameGame, monitor: nil) != EmulatorCommand(
    arguments: mameBase + ["-window", "somegame"],
    environment: mameEnvironment
) {
    fputs("mame window: \(Launcher.commandLine(for: mameGame, monitor: nil))\n", stderr)
    failed = true
}
if Launcher.commandLine(for: mameGame, monitor: dell) != EmulatorCommand(
    arguments: mameBase + ["-nowindow", "-screen", "screen1", "somegame"],
    environment: mameEnvironment.merging(["SDL_VIDEO_MAC_FULLSCREEN_SPACES": "0"]) { $1 }
) {
    fputs("mame full screen: \(Launcher.commandLine(for: mameGame, monitor: dell))\n", stderr)
    failed = true
}
if Launcher.arguments(for: mameGame) != mameBase + ["-window", "somegame"] {
    fputs("mame arguments: \(Launcher.arguments(for: mameGame))\n", stderr)
    failed = true
}
if GameSystem.arcade.emulators != [.fbneo, .mame] || Emulator.mame.systems != [.arcade] || GameSystem.arcade.emulator != .fbneo {
    fputs("arcade emulators\n", stderr)
    failed = true
}
// A MAME folder scans as Arcade for MAME. Its BIOS and device sets are not games; a set MAME lists is titled by it.
let mameFolder = FileManager.default.temporaryDirectory.appending(path: "nostalgia-verify-mame")
try? FileManager.default.removeItem(at: mameFolder)
try? FileManager.default.createDirectory(at: mameFolder, withIntermediateDirectories: true)
for name in ["somegame", "neogeo", "qsound", "unknown"] {
    FileManager.default.createFile(atPath: mameFolder.appending(path: "\(name).zip").path, contents: Data())
}
var mameSets: [String: ArcadeSet] = [:]
ArcadeList.parse("""
\t<machine name="somegame" sourcefile="snk/neogeo.cpp" romof="neogeo">
\t\t<description>Some Game - Subtitle</description>
\t\t<year>1996</year>
\t</machine>
\t<machine name="neogeo" sourcefile="snk/neogeo.cpp" isbios="yes">
\t\t<description>Neo-Geo MV-6F</description>
\t</machine>
\t<machine name="qsound" sourcefile="devices/sound/qsound.cpp" isdevice="yes" runnable="no">
\t\t<description>Q-Sound</description>
\t</machine>
""", into: &mameSets)
let mameScan = Scanner.scan(
    folders: [SourceFolder(system: .arcade, path: mameFolder.path, emulator: .mame)],
    arcade: [:],
    mame: mameSets
)
if mameScan.map(\.title).sorted() != ["Some Game - Subtitle", "unknown"]
    || mameScan.contains(where: { $0.system != .arcade || $0.emulator != .mame }) {
    fputs("mame scan: \(mameScan.map { "\($0.title) \($0.system) \($0.emulator)" })\n", stderr)
    failed = true
}
try? FileManager.default.removeItem(at: mameFolder)
// The library and the settings saved before MAME have the system's emulator.
let oldGame = try? JSONDecoder().decode(Game.self, from: Data(#"{"path":"/Games/Arcade/somegame.zip","title":"Some Game","system":"arcade"}"#.utf8))
let oldFolder = try? JSONDecoder().decode(SourceFolder.self, from: Data(#"{"system":"arcade","path":"/Games/Arcade"}"#.utf8))
if oldGame?.emulator != .fbneo || oldFolder?.emulator != .fbneo {
    fputs("saved before MAME: \(String(describing: oldGame)) \(String(describing: oldFolder))\n", stderr)
    failed = true
}
if let encoded = try? JSONEncoder().encode(mameGame),
   (try? JSONDecoder().decode(Game.self, from: encoded))?.emulator != .mame {
    fputs("mame game round trip\n", stderr)
    failed = true
}
let tmp = FileManager.default.temporaryDirectory.path
if ConfigImport.mesenGameFolder("\u{FEFF}{\"Preferences\": {\"OverrideGameFolder\": true, \"GameFolder\": \"\(tmp)\"}}") != PathList.normalize(tmp)
    || ConfigImport.mesenGameFolder("{\"Preferences\": {\"OverrideGameFolder\": false, \"GameFolder\": \"\(tmp)\"}}") != nil {
    fputs("mesen game folder\n", stderr)
    failed = true
}
let homePath = FileManager.default.homeDirectoryForCurrentUser.path
if ConfigImport.blastemInitialPath("ui {\n\tinitial_path $HOME\n}\n", home: homePath) != nil
    || ConfigImport.blastemInitialPath("ui {\n\tinitial_path \(tmp)\n}\n", home: homePath) != PathList.normalize(tmp) {
    fputs("blastem initial path\n", stderr)
    failed = true
}
if ConfigImport.mameRomPaths(showconfig: "rompath                   \"$HOME/does-not-exist;roms;/tmp\"\n") != [PathList.normalize("/tmp")] {
    fputs("mame rompath: \(ConfigImport.mameRomPaths(showconfig: "rompath  \"roms;/tmp\""))\n", stderr)
    failed = true
}

if Emulator.allCases.filter(\.isCommandLine) != [.mupen64plus, .blastem, .fbneo, .mame] {
    fputs("command-line emulators\n", stderr)
    failed = true
}
if Emulator.allCases.filter(\.runsAsChildProcess) != [.mupen64plus, .mesen, .blastem, .ymir, .fbneo, .mame] {
    fputs("child-process emulators\n", stderr)
    failed = true
}

let launched = LaunchedEmulator(path: "/Emulators/DuckStation.app", bundleIdentifier: "com.github.stenzek.duckstation")
if !launched.matches(bundleIdentifier: "com.github.stenzek.duckstation", bundlePath: "/Volumes/Games/DuckStation.app") {
    fputs("stop matches bundle\n", stderr)
    failed = true
}
if launched.matches(bundleIdentifier: "net.pcsx2.pcsx2", bundlePath: "/Applications/PCSX2.app") {
    fputs("stop matches a different emulator\n", stderr)
    failed = true
}
if !launched.matches(bundleIdentifier: nil, bundlePath: "/Emulators/DuckStation.app/") {
    fputs("stop matches path\n", stderr)
    failed = true
}

let magic = QtByteArray.unescape(#"\x1\xd9\xd0\xcb\0\x3\0\0"#)
if magic != Data([0x01, 0xD9, 0xD0, 0xCB, 0x00, 0x03, 0x00, 0x00]) {
    fputs("byte array magic: \(magic.map { String(format: "%02x", $0) }.joined())\n", stderr)
    failed = true
}
let mixed = QtByteArray.unescape(#"\0\0\x1t"#)
if mixed != Data([0x00, 0x00, 0x01, 0x74]) {
    fputs("byte array mixed\n", stderr)
    failed = true
}

let original = QtWindowGeometry(
    frame: .init(x: 10, y: 20, width: 800, height: 600),
    normal: .init(x: 10, y: 20, width: 800, height: 600),
    screenNumber: 0,
    maximized: 1,
    fullScreen: 0,
    screenWidth: 1440,
    geometry: .init(x: 12, y: 24, width: 800, height: 600)
)
let encodedGeometry = original.encoded()
func storedInt(_ data: Data, _ offset: Int) -> Int32 {
    data.subdata(in: offset..<offset + 4).withUnsafeBytes { Int32(bigEndian: $0.loadUnaligned(as: Int32.self)) }
}
// QRect is left, top, inclusive right, inclusive bottom. The third field is not the width.
if storedInt(encodedGeometry, 16) != 10 + 800 - 1 || storedInt(encodedGeometry, 20) != 20 + 600 - 1 {
    fputs("geometry stores width where Qt reads the right edge\n", stderr)
    failed = true
}
guard QtWindowGeometry(data: encodedGeometry) == original else {
    fputs("geometry roundtrip\n", stderr)
    exit(1)
}
let monitor = MonitorFrame(
    number: 2,
    originX: -1880,
    originY: 40,
    width: 1920,
    height: 1080,
    screenX: -1920,
    screenY: 0
)
guard let moved = DisplayConfig.placeGeometry(original.encoded().base64EncodedString(), on: monitor, fullScreen: true),
      let movedData = Data(base64Encoded: moved),
      let movedGeometry = QtWindowGeometry(data: movedData) else {
    fputs("geometry place\n", stderr)
    exit(1)
}
if movedGeometry.screenNumber != 1 || movedGeometry.fullScreen != 1 || movedGeometry.frame.x != -1880 || movedGeometry.screenWidth != 1920 {
    fputs("geometry fields \(movedGeometry)\n", stderr)
    failed = true
}
let escaped = "@ByteArray(\(QtByteArray.escape(original.encoded())))"
guard let placedEscaped = DisplayConfig.placeGeometry(escaped, on: nil, fullScreen: false),
      placedEscaped.hasPrefix("@ByteArray("),
      let cleared = QtWindowGeometry(data: QtByteArray.unescape(String(placedEscaped.dropFirst("@ByteArray(".count).dropLast()))) else {
    fputs("geometry escape\n", stderr)
    exit(1)
}
if cleared.fullScreen != 0 || cleared.frame.x != 10 || cleared.maximized != 1 {
    fputs("geometry clear fullscreen\n", stderr)
    failed = true
}

let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
let installed = [
    home.appendingPathComponent("PCSX2/inis/PCSX2.ini").path: ("UI", "MainWindowGeometry"),
    home.appendingPathComponent("Dolphin/Config/Qt.ini").path: ("mainwindow", "geometry"),
]
for (path, sectionKey) in installed {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
    let stored = INIFile.parse(text).values(section: sectionKey.0, key: sectionKey.1).first
    if let stored, DisplayConfig.placeGeometry(stored, on: monitor, fullScreen: true) == nil {
        fputs("installed geometry did not parse: \(path)\n", stderr)
        failed = true
    }
}

let support = FileManager.default.temporaryDirectory.appendingPathComponent("nostalgia-display-\(UUID().uuidString)", isDirectory: true)
do {
    try FileManager.default.createDirectory(at: support.appendingPathComponent("DuckStation"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: support.appendingPathComponent("PCSX2").appendingPathComponent("inis"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: support.appendingPathComponent("Flycast"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: support.appendingPathComponent("Dolphin").appendingPathComponent("Config"), withIntermediateDirectories: true)
    try "[Main]\nStartFullscreen = false\nMainWindowX = 10\n\n[UI]\nMainWindowX = 20\nMainWindowY = 30\nMainWindowWidth = 900\nMainWindowHeight = 700\n".write(to: support.appendingPathComponent("DuckStation").appendingPathComponent("settings.ini"), atomically: true, encoding: .utf8)
    try "[UI]\nStartFullscreen = false\nMainWindowGeometry = \(original.encoded().base64EncodedString())\n".write(to: support.appendingPathComponent("PCSX2").appendingPathComponent("inis").appendingPathComponent("PCSX2.ini"), atomically: true, encoding: .utf8)
    try "[window]\nfullscreen = no\nleft = 10\n".write(to: support.appendingPathComponent("Flycast").appendingPathComponent("emu.cfg"), atomically: true, encoding: .utf8)
    try "[Core]\nSIDevice0 = 6\n".write(to: support.appendingPathComponent("Dolphin").appendingPathComponent("Config").appendingPathComponent("Dolphin.ini"), atomically: true, encoding: .utf8)
    try "[mainwindow]\ngeometry=\(escaped)\n[renderwidget]\ngeometry=\(escaped)\n".write(to: support.appendingPathComponent("Dolphin").appendingPathComponent("Config").appendingPathComponent("Qt.ini"), atomically: true, encoding: .utf8)

    DisplayConfig.apply(emulator: .duckstation, display: fullScreen, monitor: monitor, supportRoot: support)
    DisplayConfig.apply(emulator: .pcsx2, display: fullScreen, monitor: monitor, supportRoot: support)
    DisplayConfig.apply(emulator: .flycast, display: fullScreen, monitor: monitor, supportRoot: support)
    DisplayConfig.apply(emulator: .dolphin, display: fullScreen, monitor: monitor, supportRoot: support)

    let duck = INIFile.parse(try String(contentsOf: support.appendingPathComponent("DuckStation").appendingPathComponent("settings.ini"), encoding: .utf8))
    if duck.values(section: "Main", key: "StartFullscreen") != ["true"]
        || !duck.values(section: "Main", key: "MainWindowX").isEmpty
        || duck.values(section: "UI", key: "MainWindowX") != ["-1880"]
        || duck.values(section: "UI", key: "MainWindowWidth") != ["900"] {
        fputs("duckstation display\n", stderr)
        failed = true
    }
    let dolphinQt = INIFile.parse(try String(contentsOf: support.appendingPathComponent("Dolphin").appendingPathComponent("Config").appendingPathComponent("Qt.ini"), encoding: .utf8))
    let dolphinGeometry = dolphinQt.values(section: "mainwindow", key: "geometry").first ?? ""
    let dolphinInner = dolphinGeometry.hasPrefix("@ByteArray(")
        ? String(dolphinGeometry.dropFirst("@ByteArray(".count).dropLast())
        : dolphinGeometry
    if let parsed = QtWindowGeometry(data: QtByteArray.unescape(dolphinInner)) {
        if parsed.fullScreen != 0 || parsed.screenNumber != 1 || parsed.frame.x != -1880
            || parsed.frame.y != 40 || parsed.frame.width != 640 || parsed.frame.height != 480
            || parsed.screenWidth != 1920 {
            fputs("dolphin geometry \(parsed)\n", stderr)
            failed = true
        }
    } else {
        fputs("dolphin geometry missing\n", stderr)
        failed = true
    }
    let fly = INIFile.parse(try String(contentsOf: support.appendingPathComponent("Flycast").appendingPathComponent("emu.cfg"), encoding: .utf8))
    if fly.values(section: "window", key: "fullscreen") != ["yes"] || fly.values(section: "window", key: "left") != ["-1880"] {
        fputs("flycast display\n", stderr)
        failed = true
    }
    let dolphinIni = INIFile.parse(try String(contentsOf: support.appendingPathComponent("Dolphin").appendingPathComponent("Config").appendingPathComponent("Dolphin.ini"), encoding: .utf8))
    if dolphinIni.values(section: "Display", key: "Fullscreen") != ["True"]
        || dolphinIni.values(section: "Display", key: "RenderToMain") != ["False"]
        || dolphinIni.values(section: "Core", key: "SIDevice0") != ["6"] {
        fputs("dolphin display\n", stderr)
        failed = true
    }

    DisplayConfig.apply(emulator: .duckstation, display: .window, monitor: nil, supportRoot: support)
    DisplayConfig.apply(emulator: .flycast, display: .window, monitor: nil, supportRoot: support)
    DisplayConfig.apply(emulator: .dolphin, display: .window, monitor: nil, supportRoot: support)
    let duckWindow = INIFile.parse(try String(contentsOf: support.appendingPathComponent("DuckStation").appendingPathComponent("settings.ini"), encoding: .utf8))
    if duckWindow.values(section: "Main", key: "StartFullscreen") != ["false"] || duckWindow.values(section: "UI", key: "MainWindowX") != ["-1880"] {
        fputs("window keeps origin\n", stderr)
        failed = true
    }
    let flyWindow = INIFile.parse(try String(contentsOf: support.appendingPathComponent("Flycast").appendingPathComponent("emu.cfg"), encoding: .utf8))
    if flyWindow.values(section: "window", key: "fullscreen") != ["no"] {
        fputs("flycast window\n", stderr)
        failed = true
    }
    let dolphinWindowQt = INIFile.parse(try String(contentsOf: support.appendingPathComponent("Dolphin").appendingPathComponent("Config").appendingPathComponent("Qt.ini"), encoding: .utf8))
    let dolphinWindowGeometry = dolphinWindowQt.values(section: "mainwindow", key: "geometry").first ?? ""
    let dolphinWindowInner = dolphinWindowGeometry.hasPrefix("@ByteArray(")
        ? String(dolphinWindowGeometry.dropFirst("@ByteArray(".count).dropLast())
        : dolphinWindowGeometry
    if QtWindowGeometry(data: QtByteArray.unescape(dolphinWindowInner))?.fullScreen != 0 {
        fputs("dolphin window clears fullscreen\n", stderr)
        failed = true
    }
    let dolphinWindowIni = INIFile.parse(try String(contentsOf: support.appendingPathComponent("Dolphin").appendingPathComponent("Config").appendingPathComponent("Dolphin.ini"), encoding: .utf8))
    if dolphinWindowIni.values(section: "Display", key: "Fullscreen") != ["False"]
        || dolphinWindowIni.values(section: "Display", key: "RenderToMain") != ["True"] {
        fputs("dolphin window display\n", stderr)
        failed = true
    }
} catch {
    fputs("display config: \(error)\n", stderr)
    failed = true
}
try? FileManager.default.removeItem(at: support)

// Mesen's settings.json starts with a byte order mark. The rewrite moves the window and keeps the pad mapping.
let mesenSupport = FileManager.default.temporaryDirectory.appendingPathComponent("nostalgia-mesen-\(UUID().uuidString)", isDirectory: true)
do {
    let folder = mesenSupport.appendingPathComponent("Mesen2")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("settings.json")
    let json = #"{"Preferences":{"SingleInstance":true,"Theme":"Light"},"MainWindow":{"WindowSize":{"Width":512,"Height":473},"WindowLocation":{"X":48,"Y":48}},"Nes":{"Port1":{"Mapping1":{"A":4096}}}}"#
    try (Data([0xEF, 0xBB, 0xBF]) + Data(json.utf8)).write(to: file)
    func mesenSettings() -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? [:]
    }
    DisplayConfig.apply(emulator: .mesen, display: fullScreen, monitor: dell, supportRoot: mesenSupport)
    let placed = mesenSettings()
    let location = (placed["MainWindow"] as? [String: Any])?["WindowLocation"] as? [String: Int]
    let preferences = placed["Preferences"] as? [String: Any]
    let mapping = ((placed["Nes"] as? [String: Any])?["Port1"] as? [String: Any])?["Mapping1"] as? [String: Int]
    if location != ["X": -2512, "Y": -98] || preferences?["SingleInstance"] as? Bool != false
        || preferences?["Theme"] as? String != "Light" || mapping?["A"] != 4096 {
        fputs("mesen display: \(placed)\n", stderr)
        failed = true
    }
    DisplayConfig.apply(emulator: .mesen, display: .window, monitor: nil, supportRoot: mesenSupport)
    if (mesenSettings()["MainWindow"] as? [String: Any])?["WindowLocation"] as? [String: Int] != ["X": -2512, "Y": -98] {
        fputs("mesen window keeps origin\n", stderr)
        failed = true
    }
} catch {
    fputs("mesen settings: \(error)\n", stderr)
    failed = true
}
try? FileManager.default.removeItem(at: mesenSupport)

// Ymir.toml: full screen names the display by name and top-left corner; a window turns full screen off again.
let ymirSupport = FileManager.default.temporaryDirectory.appendingPathComponent("nostalgia-ymir-\(UUID().uuidString)", isDirectory: true)
do {
    let folder = ymirSupport.appendingPathComponent("StrikerX3/Ymir")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("Ymir.toml")
    try """
    [Video]
    FullScreen = false
    GraphicsBackend = 'Metal'

        [Video.Enhancements]
        Deinterlace = false

        [Video.FullScreenDisplay]
        Name = ''
        X = 0
        Y = 0

        [Video.FullScreenMode]
        Borderless = true

    """.write(to: file, atomically: true, encoding: .utf8)
    var named = dell
    named.name = "DELL UP2715K"
    DisplayConfig.apply(emulator: .ymir, display: fullScreen, monitor: named, supportRoot: ymirSupport)
    var parsed = INIFile.parse(try String(contentsOf: file, encoding: .utf8))
    if parsed.values(section: "Video", key: "FullScreen") != ["true"]
        || parsed.values(section: "Video.FullScreenDisplay", key: "Name") != ["DELL UP2715K"]
        || parsed.values(section: "Video.FullScreenDisplay", key: "X") != ["-2560"]
        || parsed.values(section: "Video.FullScreenDisplay", key: "Y") != ["-146"]
        || parsed.values(section: "Video.FullScreenMode", key: "Borderless") != ["true"]
        || parsed.values(section: "Video", key: "GraphicsBackend") != ["'Metal'"] {
        fputs("ymir display: \(parsed.sections)\n", stderr)
        failed = true
    }
    DisplayConfig.apply(emulator: .ymir, display: .window, monitor: nil, supportRoot: ymirSupport)
    parsed = INIFile.parse(try String(contentsOf: file, encoding: .utf8))
    if parsed.values(section: "Video", key: "FullScreen") != ["false"]
        || parsed.values(section: "Video.FullScreenDisplay", key: "Name") != ["DELL UP2715K"] {
        fputs("ymir window: \(parsed.sections)\n", stderr)
        failed = true
    }
} catch {
    fputs("ymir settings: \(error)\n", stderr)
    failed = true
}
try? FileManager.default.removeItem(at: ymirSupport)

if failed {
    exit(1)
}
}
