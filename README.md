# Nostalgia

Provisional. The app is early and the notes below will change.

Nostalgia is a native macOS launcher. It lists the games already configured in DuckStation, PCSX2, Flycast, and Dolphin, and starts them from one window. BIOS, controllers, and per-game options stay in the original emulators. The interface is in English.

## What it does

- Reads each emulator's ROM folders from its own configuration
- Lists boot files only, so a `.cue` is indexed and the sibling `.bin` tracks are not
- Launches the matching emulator in a window, or full screen on a chosen monitor. Play becomes Stop while that emulator is running, and Stop quits it. Another game does not start until it quits. Closing the emulator returns Play
- Filters the list by system
- Shows the selected game in a side column, with a cover when one is available from the local OpenEmu library or a public thumbnail set
- Shows the release year, developer, and publisher of each game, from the emulators' and OpenEmu's databases or from Wikidata
- Switches between the list and a grid of covers that fills the window

## Requirements

- macOS 15 or later
- The emulators installed, with their game folders already set

## Build

Open `Nostalgia.xcodeproj` and run the Nostalgia scheme.

The app is not sandboxed, because it reads the emulators' configuration and ROM folders.
