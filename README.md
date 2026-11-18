# Nostalgia

Provisional. The app is early and the notes below will change.

Nostalgia is a native macOS launcher. It lists the games already configured in DuckStation, PCSX2, Flycast, Dolphin, Mupen64Plus, FinalBurn Neo, MAME, Mesen, BlastEm, and Ymir, and starts them from one window. BIOS, controllers, and per-game options stay in the original emulators. The interface is in English.

## What it does

- Opens on a setup window the first time, with the emulators found on the Mac already chosen and their folders filled in
- Reads each emulator's ROM folders from its own configuration. Mupen64Plus and Ymir keep none, so their folders start empty for you to add
- Lists boot files only, so a `.cue` is indexed and the sibling `.bin` tracks are not
- Launches the matching emulator in a window, or full screen on a chosen monitor. Play becomes Stop while that emulator is running, and Stop quits it. Another game does not start until it quits. Closing the emulator returns Play
- Filters the list by system. Arcade holds the sets of FinalBurn Neo and of MAME, each from its own folders
- Shows the selected game in a side column, with a cover when one is available from the local OpenEmu library or a public thumbnail set
- Shows the release year, developer, publisher, and genre of each game, from the emulators' and OpenEmu's databases or from Wikidata
- Keeps the library in a file of its own, so it opens at once. Sync Library adds new games and drops removed ones; Rebuild Library looks everything up again
- Lets the title, details, and cover of a game be edited in the side column, or looked up again one at a time
- Switches between the list and a grid of covers that fills the window
- Updates itself from the GitHub releases

## Requirements

- macOS 15 or later
- The emulators installed and set up on their own, with their game folders and pads already configured. Nostalgia is checked against these versions:

| Emulator | Systems | Version |
|---|---|---|
| DuckStation | PlayStation | 0.1-12640 |
| PCSX2 | PlayStation 2 | 2.8.2 |
| Flycast | Dreamcast | 2.7 |
| Dolphin | GameCube, Wii | 2609b |
| Mupen64Plus | Nintendo 64 | 2.6.0 |
| FinalBurn Neo (SDL2 port) | Arcade | 1.0.0.03 |
| MAME | Arcade | 0.289 |
| Mesen 2 | NES, SNES, Master System | 2.1.1 |
| BlastEm | Mega Drive | 1.0.0 |
| Ymir | Saturn | 0.4.1 |

- Full screen on a monitor other than the main one needs a FinalBurn Neo and a BlastEm built to read `SDL_VIDEO_WINDOW_POS`; stock builds open on the menu bar display

## Build

Open `Nostalgia.xcodeproj` and run the Nostalgia scheme.

The app is not sandboxed, because it reads the emulators' configuration and ROM folders.

`Scripts/release.sh <version>` publishes a release that installed copies update to. It needs the Sparkle signing key in the login keychain.
