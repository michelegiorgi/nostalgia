# Nostalgia

Provisional. The app is early and the notes below will change.

Nostalgia is a native macOS launcher. It lists the games already configured in DuckStation, PCSX2, Flycast, Dolphin, Mupen64Plus, FinalBurn Neo, MAME, Mesen, BlastEm, and Ymir, and starts them from one window. BIOS, controllers, and per-game options stay in the original emulators. The interface is in English.

## What it does

- Opens on a setup window the first time, with the emulators found on the Mac already chosen and their folders filled in
- Reads each emulator's ROM folders from its own configuration. Nintendo 64, NES, SNES, Master System, Mega Drive, and Saturn start from OpenEmu's ROM folders, because Mupen64Plus, Mesen, BlastEm, and Ymir keep none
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
- The emulators installed, with their game folders already set. Mupen64Plus comes from Homebrew (`brew install mupen64plus`). FinalBurn Neo is built from source with a small local patch; the steps are in `docs/adr/0010-command-line-emulators.md`. BlastEm is built from source with a small local patch, using files from Homebrew's `blastem`; the steps are in the same document. MAME comes from Homebrew (`brew install mame`), already set up with its own pads. Mesen 2 and Ymir are the macOS releases from their GitHub pages, in `/Applications`

## Build

Open `Nostalgia.xcodeproj` and run the Nostalgia scheme.

The app is not sandboxed, because it reads the emulators' configuration and ROM folders.

`Scripts/release.sh <version>` publishes a release that installed copies update to. It needs the Sparkle signing key in the login keychain.
