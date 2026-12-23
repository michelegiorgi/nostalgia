# Nostalgia

Nostalgia is the single window that lists games from the emulators already installed on the Mac and starts the one the user picks.

## Language

**Emulator**:
DuckStation, PCSX2, Flycast, Dolphin, Mupen64Plus, FinalBurn Neo, MAME, Mesen, BlastEm, or Ymir, the program that actually runs a game. Mupen64Plus, FinalBurn Neo, MAME, and BlastEm are command-line emulators: executables with no app bundle, which Nostalgia runs itself. Mesen and Ymir are applications, but Nostalgia runs the executable inside each bundle itself too.
_Avoid_: core, backend

**System**:
One console family Nostalgia can filter on: PlayStation, PlayStation 2, Dreamcast, Nintendo 64, GameCube, Wii, NES, SNES, Master System, Mega Drive, Saturn, or Arcade, in the order of the system filter. Arcade is every set FinalBurn Neo runs, Neo Geo included, and every set MAME runs, whatever the machine. It is the one system with two emulators; each game belongs to the emulator whose folder it was found in.
_Avoid_: platform, console

**Game**:
One boot file Nostalgia can select and launch.
_Avoid_: ROM, as the name of the row; title, when what is meant is the file

**Boot file**:
The file an emulator opens to start a game, such as a cue sheet, a disc image, or a GameCube disc.
_Avoid_: track, dump

**BIOS set**:
An arcade archive a game needs and that is not a game itself, such as `neogeo.zip`.
_Avoid_: system ROM, firmware

**Track**:
A file that belongs to a boot file and is not itself a game, such as a `.bin` next to a `.cue`.
_Avoid_: ROM, disc

**Library**:
The set of games Nostalgia found in the emulators' folders, as the last sync or rebuild left it, with the user's edits.
_Avoid_: catalog, collection

**Setup**:
The window of a first launch, which walks through the emulators step by step before the main window opens.
_Avoid_: wizard, onboarding

**Sync**:
Adding the games found in the folders since the last sync and dropping the ones whose file is gone, leaving every other game as it is.
_Avoid_: rescan, refresh

**Rebuild**:
Scanning the folders and looking up every game from the start, edits lost.
_Avoid_: reset, reindex

**Inspector**:
The column on the right of the window that shows the selected game.
_Avoid_: sidebar, detail panel, scheda

**Display**:
How a game is shown when it starts: a window, or full screen on one monitor. The monitors are numbered from the display that shows the menu bar, and the choice stays until it is changed.
_Avoid_: video mode, screen mode

**Cover**:
The box image shown for a game in the inspector, the grid, and Box Flow.
_Avoid_: thumbnail, artwork, boxart

**Grid**:
The layout that shows the library as covers with names, across the whole window, without the inspector.
_Avoid_: gallery, tiles

**Box Flow**:
The layout that shows the library as a row of 3D boxes, the selected game in the middle, across the whole window, without the inspector.
_Avoid_: Cover Flow, carousel, shelf

**Box**:
The 3D packaging a game stands in, in Box Flow, shaped as its system's games were sold.
_Avoid_: model, case, as the name for all of them

**List**:
The default layout, a table of games next to the inspector.
_Avoid_: table view, rows
