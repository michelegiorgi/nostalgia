# Nostalgia

All your retro games in one Mac app. Nostalgia gathers the games of the emulators installed on your Mac into one clean, native window, and starts them from there.

See it in action at [nostalgia.giorgi.io](https://nostalgia.giorgi.io).

![The Nostalgia window: the list of games, with the cover and details of the selected one beside it](docs/cover.png)

Nostalgia does not condone piracy. It includes no games and no BIOS files, and it does not replace the emulators. For each system you want in Nostalgia, install its emulator, set it up, and bring copies of games you own.

## Features

- Catalogs your games with covers, release year, developer, publisher, and genre from several databases
- Works with the macOS emulators of the best-loved consoles and arcade machines of the '80s, '90s, and 2000s
- Starts a game straight from Nostalgia, in a window or full screen, with no emulator to open first
- Shows the library as a list, as a grid of covers, or as a row of 3D boxes, each in its system's packaging
- Filters by system and searches by title
- Syncs the library at launch or when you ask, or rebuilds it from scratch
- Adds games dragged onto the window to the right emulator's folder, recognising the system from the file
- Lets you edit the title, details, and cover of any game
- Remembers the window, its layout and columns, your preferences, and the last game you selected, and brings them back when you reopen it
- Sets itself up on first launch, with the installed emulators found and their game folders filled in
- Updates itself from the GitHub releases

## Supported emulators

Nostalgia is checked on macOS 27.3.1, against these versions:

| Emulator | Type | Systems | Version |
|---|---|---|---|
| [DuckStation](https://www.duckstation.org/) | App | PlayStation | 0.1-13381 |
| [PCSX2](https://pcsx2.net/) | App | PlayStation 2 | 2.8.2 |
| [Flycast](https://github.com/flyinghead/flycast) | App | Dreamcast | 2.7 |
| [Dolphin](https://dolphin-emu.org/) | App | GameCube, Wii | 2612 |
| [Mupen64Plus](https://mupen64plus.org/) | CLI | Nintendo 64 | 2.6.0 |
| [Mesen](https://www.mesen.ca/) | App | NES, SNES, Master System | 2.1.1 |
| [BlastEm](https://www.retrodev.com/blastem/) | CLI | Mega Drive | 1.0.0 |
| [Ymir](https://github.com/StrikerX3/Ymir) | App | Saturn | 0.4.3 |
| [FinalBurn Neo](https://github.com/finalburnneo/FBNeo) (SDL2 port) | CLI | Arcade | 1.0.0.03 |
| [MAME](https://www.mamedev.org/) | CLI | Arcade | 0.289 |

Each version listed is the latest one available, and tested, when the app was released. Nostalgia may also work with an older or a newer version.

Full screen on a monitor other than the main one needs a FinalBurn Neo and a BlastEm built to read `SDL_VIDEO_WINDOW_POS`.

## Requirements

- macOS 15 or later
- At least one of the emulators above, installed and set up on its own

## Build

Open `Nostalgia.xcodeproj` and run the Nostalgia scheme.

The app is not sandboxed, because it reads the emulators' configuration and game folders.

`Scripts/release.sh <version>` publishes a release that installed copies update to. It needs the Sparkle signing key in the login keychain.

## License

Nostalgia is released under the [GNU General Public License, version 3](LICENSE).

The emulator icons included in the app belong to their respective projects and are not covered by this license.
