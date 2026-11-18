# Command-line emulators

OpenEmu is not used. Each system it ran (Nintendo 64, then SNES, NES, Saturn, Neo Geo, and the rest) gets its own emulator, added to Nostalgia once it runs well on its own. Most of those emulators are command-line programs, so Nostalgia runs them itself as child processes (see [0002-launch-commands.md](0002-launch-commands.md)). Wrapping each one in a small `.app` only to call the executable was rejected as an extra app to build and keep. Mupen64Plus for Nintendo 64 was the first one, FinalBurn Neo for Arcade the second, and BlastEm for Mega Drive is another. MAME runs Arcade too, beside FinalBurn Neo, from folders of its own. Mesen, for NES, SNES, and Master System, and Ymir, for Saturn, are applications; Nostalgia still runs the executable in each bundle as a child process.

How the emulators are installed, patched, configured, and mapped to pads on the author's Mac is in [../personal-setup.md](../personal-setup.md). It is outside Nostalgia, and this document only records what Nostalgia expects from each emulator.

## Pads in a child process

Every emulator here reads the pads itself, through SDL or Apple's GameController framework. A child process does not become the active app, and on macOS a pad claimed by the system's game controller driver (a Switch Pro Controller, for one) reaches only the active app unless SDL is told to take background events. `Launcher.commandLine` passes `SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1` to every SDL emulator. Mesen becomes the active app when Nostalgia starts it, so it needs no background setting.

## Adding the next one

1. Find where it keeps its config on macOS, and whether that config names the game folders.
2. Diff the config file before and after runs with each flag Nostalgia might pass. Mupen64Plus writes `--gfx`, `--windowed`, `--fullscreen`, and `--resolution` back into `mupen64plus.cfg` when it exits. A flag that persists is either passed on every launch or never passed.
3. Send SIGTERM to a running game. It has to exit 0 and keep its saves, because that is Stop. Mupen64Plus ignores SIGINT. Mesen ignores both, and quits only as an application.
4. Find how the emulator picks a monitor for full screen, then check where the window lands with `swift Scripts/windows.swift <pid>`. Do not use screenshots. A full-screen window matches the monitor's frame: at layer 25 for exclusive full screen (Mupen64Plus), at layer 0 for desktop full screen (FinalBurn Neo). `SDL_VIDEO_WINDOW_POS` is not an SDL feature; Mupen64Plus reads it, and FinalBurn Neo and BlastEm read it only in a build patched for it. `SDL_VIDEO_FULLSCREEN_DISPLAY` does not work through sdl2-compat. An emulator that centres its window on the main display opens full screen only there.
5. Launch it from a shell in the background, as Nostalgia does, and check the pads still answer.
6. In Nostalgia, add the `Emulator` case (`isCommandLine`, `runsAsChildProcess`, `defaultLocations`) and the `GameSystem` case (title, boot extensions, Wikidata ID, years, libretro thumbnail repository, OpenVGDB system ID). Set `Emulator.testedVersion` to the version checked, and teach `EmulatorVersion.read` how to ask it, without opening a window. Add `Launcher.commandLine` arguments for the emulator, and read its game folder in `ConfigImport` when its configuration names one. Then add the expected count and arguments to `Scripts/verify.swift`.

Saved settings keep their folders, so a new system's folder shows up after that emulator's Restore Default Folders, or after adding it in Settings. A missing emulator path is filled in at launch.

## Nintendo 64 with Mupen64Plus

Mupen64Plus 2.6 from Homebrew. It keeps no game folder, so its folders start empty. Its config is `~/Library/Application Support/Mupen64Plus/mupen64plus.cfg`.

## Arcade with FinalBurn Neo

MAME was first rejected as too general, and FinalBurn Neo stays the Arcade emulator for the sets in its folders. It has no Homebrew formula and no current macOS release, and its own macOS app (`fbn-mac`) has no joystick support, so Nostalgia expects the SDL2 port from the main repository, built from source. Full screen lands on the chosen monitor only in a build that reads `SDL_VIDEO_WINDOW_POS`; stock FinalBurn Neo always opens on the menu bar display.

Nostalgia reads the ROM folders from `szAppRomPaths` in `~/Library/Application Support/fbneo/config/fbneo.ini`, and the titles and BIOS sets from the DATs `fbneo -dat` writes. A game is started by its set name, which FinalBurn Neo finds in its own folders.

## Arcade with MAME as well

MAME was added later for the sets FinalBurn Neo does not run, with folders of its own. Nostalgia expects MAME from Homebrew, already set up with its pads; it only chooses a window or full screen on a monitor and stops it. Every set in a MAME folder is an Arcade game, whatever the machine, so the system filter keeps one Arcade and the two emulators are told apart by their folders and the Emulator column. A game records the emulator of the folder it came from, and a library or settings saved before MAME read as FinalBurn Neo.

MAME reads both `~/Library/Application Support/mame/mame.ini` and `~/.mame/mame.ini`; a key in the first wins, and the second fills the rest. Pads in a child process need `background_input 1` in one of them. It is built against SDL3 and names the monitors `screen0` and up, in the order of `NSScreen.screens`, starting with the menu bar display. `SDL_VIDEO_WINDOW_POS` is not needed. Its full screen at layer 25 matches the monitor's frame with `SDL_VIDEO_MAC_FULLSCREEN_SPACES=0`; without it, it is a Space of its own and leaves out the notch area.

MAME ignores SIGTERM and SIGINT, and `NSRunningApplication.terminate()` too, which is why it is stopped through a Lua script and a stop file; see [0002-launch-commands.md](0002-launch-commands.md). A script given with `-autoboot_script` starts once emulated time runs, so the information screen, which waits for a key, holds it back: Nostalgia passes `-skip_gameinfo`.

## NES, SNES, and Master System with Mesen

Mesen 2 runs all three, and also accepts any `.nes` file whatever its name. FinalBurn Neo also runs NES, but only as sets from its DAT with No-Intro names, so it was not used for that. Mesen has no Homebrew formula; Nostalgia expects the macOS release from GitHub in `/Applications`. Its settings are `~/Library/Application Support/Mesen2/settings.json`. It extracts `MesenCore.dylib` from its bundle there on every launch, so the core cannot be patched alone.

Mesen reads the pads through the GameController framework, not SDL, and numbers them in the order the framework lists them when it starts: with two pads on, player 1 is the pad switched on last, the opposite of the SDL emulators. Nostalgia leaves that order alone; swapping the ports before each launch was weighed and turned down.

Full screen is macOS's own and fills the monitor that holds the restored window, which on the built-in display leaves out the notch area. The window size is the one Mesen saved.

## Mega Drive with BlastEm

BlastEm 1.0 reads the pads through SDL, like Mupen64Plus and FinalBurn Neo. Genesis Plus GX was weighed and has no standalone macOS build; ares runs the Mega Drive too, but as a larger multi-system application. Full screen lands on the chosen monitor only in a build that reads `SDL_VIDEO_WINDOW_POS`; Homebrew's BlastEm always opens on the menu bar display. Its config is `~/.config/blastem/blastem.cfg`.

BlastEm exits 0 on SIGTERM and does not write `-f` back; `-f` flips the `fullscreen` setting in the config, which is expected to be off, so it means full screen. Full screen is desktop full screen, at layer 0. BlastEm recognises an interleaved `.smd` only when byte 1 of its header is `03`; others open black, titled UNKNOWN, and have to be converted to `.md`.

## Saturn with Ymir

Ymir 0.4, the macOS release from GitHub, in `/Applications/Ymir.app`. It reads a `.cue` with an `.iso` or `.bin` data track and MP3 audio tracks as they are. MP3 tracks came in 0.4; Mednafen, the other accurate choice, reads none, and Yabause and Kronos are less accurate. Saturn lists `.cue`, `.chd`, `.ccd`, and `.mds`, so the tracks a cue names are not games of their own. Ymir keeps no game folder, so its folders start empty.

Ymir always gets `-u`. Without it the first start asks where to keep the profile; with it the profile is `~/Library/Application Support/StrikerX3/Ymir`, where Ymir also looks for the BIOS. It reads the pads through SDL3, built into its executable, and takes `SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1` like the command-line emulators.

Ymir ignores SIGTERM and SIGINT and quits as an application, as Mesen does. `-f` turns `Video.FullScreen` on and is saved, so every launch writes `FullScreen` into `Ymir.toml`. Full screen goes to the display named in `Video.FullScreenDisplay`: its `Name`, which is the monitor's name, and its top-left corner as `X` and `Y`, in the same coordinates as `SDL_VIDEO_WINDOW_POS`.
