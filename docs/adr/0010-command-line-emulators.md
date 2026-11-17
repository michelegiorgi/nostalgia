# Command-line emulators

OpenEmu is not used. Each system it ran (Nintendo 64, then SNES, NES, Saturn, Neo Geo, and the rest) gets its own emulator, set up for the pads and then added to Nostalgia. Most of those emulators are command-line programs, so Nostalgia runs them itself as child processes (see [0002-launch-commands.md](0002-launch-commands.md)). Wrapping each one in a small `.app` only to call the executable was rejected as an extra app to build and keep. Mupen64Plus for Nintendo 64 was the first one, FinalBurn Neo for Arcade the second, and BlastEm for Mega Drive is another. MAME runs Arcade too, beside FinalBurn Neo, from folders of its own. Mesen, for NES, SNES, and Master System, and Ymir, for Saturn, are applications; Nostalgia still runs the executable in each bundle as a child process.

## Why OpenEmu went

The two 8BitDo SN30 Pro pads stay in Switch mode, because rumble works there and not in macOS mode. In Switch mode they report the Nintendo Switch Pro Controller IDs (vendor `057E`, product `2009`), and macOS's game controller driver claims them. OpenEmu reads raw HID, so it listed both pads and got no input from either. An emulator that reads pads through SDL, or through Apple's GameController framework, works in Switch mode with rumble.

## The pads, as SDL sees them

SDL (sdl2-compat over SDL3, from Homebrew) names both pads "Nintendo Switch Pro Controller". The names are the same, so an emulator has to bind them by joystick index, not by name. The index follows the order the pads connect: the pad switched on first is player 1. With one player, only one pad is on. Mupen64Plus's input plugin binds by index only; a binding by serial is not available.

| SN30 Pro | SDL joystick |
|---|---|
| B (bottom), A (right), Y (left), X (top) | button 0, 1, 2, 3 |
| Select (−), Home, Start (+) | button 4, 5, 6 |
| L3, R3 | button 7, 8 |
| L, R | button 9, 10 |
| Capture | button 11 |
| D-pad | hat 0 |
| Left stick, right stick | axes 0/1, 2/3 |
| ZL, ZR | axes 4, 5, resting at −32768 |

Emulators ship auto-config files written for older SDL numbering. Mupen64Plus matched a generic "Pro Controller" entry that put the D-pad on the trigger axes and Start on L. Each emulator gets a manual mapping from the table above, and its log has to say it uses the manual config.

## Adding the next one

1. Install it from Homebrew when it is there, and find where it keeps its config on macOS.
2. Run `Scripts/pads.c` outside the sandbox, or `swift Scripts/gamepads.swift 30 -b` for an emulator that reads the pads through Apple's GameController framework. It prints the name, the rest values, and the index behind each button. `pads 20` logs presses with the joystick number of each pad, and `pads -r` sends three rumble pulses. Rest values that are not centred hold a button down in the game, and the game then sees no new press.
3. Write the manual mapping, start a game, and read the emulator's log for the manual config and rumble. Rumble only shows in games that support it. Nintendo 64 games from before the Rumble Pak never ask for it.
4. Diff the config file before and after runs with each flag Nostalgia might pass. Mupen64Plus writes `--gfx`, `--windowed`, `--fullscreen`, and `--resolution` back into `mupen64plus.cfg` when it exits. A flag that persists is either passed on every launch or never passed.
5. Send SIGTERM to a running game. It has to exit 0 and keep its saves, because that is Stop. Mupen64Plus ignores SIGINT. Mesen ignores both, and quits only as an application.
6. Find how the emulator picks a monitor for full screen, then check where the window lands with `swift Scripts/windows.swift <pid>`. Do not use screenshots. A full-screen window matches the monitor's frame: at layer 25 for exclusive full screen (Mupen64Plus), at layer 0 for desktop full screen (FinalBurn Neo). `SDL_VIDEO_WINDOW_POS` is not an SDL feature; Mupen64Plus reads it, and FinalBurn Neo reads it only with the local patch. `SDL_VIDEO_FULLSCREEN_DISPLAY` does not work through sdl2-compat. An emulator that centres its window on the main display needs the same kind of patch.
7. Launch it from a shell in the background, as Nostalgia does, and check the pads still answer. The child process does not become the active app, and the pads in Switch mode reach only the active app unless `SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1` is set, which `Launcher.commandLine` passes to every command-line emulator.
8. In Nostalgia, add the `Emulator` case (`isCommandLine`, `runsAsChildProcess`, `defaultLocations`) and the `GameSystem` case (title, boot extensions, Wikidata ID, years, libretro thumbnail repository, OpenVGDB system ID). Set `Emulator.testedVersion` to the version set up, and teach `EmulatorVersion.read` how to ask it, without opening a window. Add `Launcher.commandLine` arguments for the emulator, and read its game folder in `ConfigImport` when its configuration names one. Then add the expected count and arguments to `Scripts/verify.swift`.

Saved settings keep their folders, so a new system's folder shows up after that emulator's Restore Default Folders, or after adding it in Settings. A missing emulator path is filled in at launch.

## Arcade with FinalBurn Neo

MAME was first rejected as too general, and FinalBurn Neo stays the Arcade emulator for the sets in its folders. FinalBurn Neo has no Homebrew formula and no current macOS release; its own macOS app (`fbn-mac`) has no joystick support. The SDL2 port in the main repository is built from source:

```
git clone https://github.com/finalburnneo/FBNeo.git ~/.local/src/FBNeo
brew install sdl2_image
cd ~/.local/src/FBNeo && make sdl2 -j$(sysctl -n hw.ncpu)
ln -s ~/.local/src/FBNeo/fbneo ~/.local/bin/fbneo
~/.local/bin/fbneo -dat
```

Run `make sdl2` from the top makefile, not `make -f makefile.sdl2`, which skips generating the driver list. On a fresh clone the first `-j` run can stop on `driverlist.h` because `src/dep/generated` did not exist yet; run it again. `fbneo -dat` writes the DATs Nostalgia reads for titles and BIOS sets; run it again after an update.

The local commit "Open the SDL2 window at SDL_VIDEO_WINDOW_POS when it is set" patches `src/intf/video/sdl/vid_sdl2.cpp` so the window opens at that point and is not re-centred afterwards. Without it, full screen always lands on the menu bar display. A second local commit, "Read the emulated CPU speed from nCpuSpeedPercent in fbneo.ini", patches `src/burner/sdl/`: the SDL port has no way to set `nBurnCPUSpeedAdjust`, which the Windows build offers in its menu. `nCpuSpeedPercent` in `fbneo.ini` is the clock in percent, from 100 to 400, and 0 leaves each game as its board ran it. It is applied after the driver starts, since the driver resets it there, and never lowers a driver's own raise (a few Neo Geo sets start at 0x10a). It is set to 200 here: some games slow down in busy scenes on the real board, and FinalBurn Neo reproduces it; at twice the clock that slowdown goes, while the games still run at the board's frame rate. It is FinalBurn Neo's setting, not a Nostalgia argument, so it holds for FinalBurn Neo started any way. Update with `git pull --rebase` so the commits stay on top, then rebuild.

The ROM folder is `szAppRomPaths[0]` in `~/Library/Application Support/fbneo/config/fbneo.ini`, set to OpenEmu's `Game Library/roms/Arcade/`. FinalBurn Neo writes its defaults there the first time a game fails to load.

FinalBurn Neo maps the pads itself through SDL's game controller layer: Select is coin, Start is start, B, A, Y, and X are buttons 1 to 4, and the left stick and the D-pad move. It resolves those buttons only for the pads that are on at that moment, and on the first launch of a game it saves the mapping in `config/games/<set>.ini` and keeps it from then on. A game first started with one pad gets player 2 on raw buttons 6 and 7 (Start and L3). The first launch of each game is made with both pads on; a game that got the wrong mapping is fixed by deleting its `.ini`.

## Arcade with MAME as well

MAME was added later for the sets FinalBurn Neo does not run, with folders of its own. It comes from Homebrew (0.289) and was already set up, pads included, before Nostalgia used it; Nostalgia only chooses a window or full screen on a monitor and stops it. Every set in a MAME folder is an Arcade game, whatever the machine, so the system filter keeps one Arcade and the two emulators are told apart by their folders and the Emulator column. A game records the emulator of the folder it came from, and a library or settings saved before MAME read as FinalBurn Neo.

MAME reads both `~/Library/Application Support/mame/mame.ini` and `~/.mame/mame.ini`; a key in the first wins, and the second fills the rest, which is where `background_input 1` comes from. It is built against SDL3 and names the monitors `screen0` and up, in the order of `NSScreen.screens` here: the built-in display, which has the menu bar, then the Dell. `SDL_VIDEO_WINDOW_POS` is not needed. Its full screen at layer 25 matches the monitor's frame with `SDL_VIDEO_MAC_FULLSCREEN_SPACES=0`; without it, it is a Space of its own and leaves out the notch area.

MAME ignores SIGTERM and SIGINT, and `NSRunningApplication.terminate()` too, which is why it is stopped through a Lua script and a stop file; see [0002-launch-commands.md](0002-launch-commands.md). A script given with `-autoboot_script` starts once emulated time runs, so the information screen, which waits for a key, holds it back: Nostalgia passes `-skip_gameinfo`.

## NES, SNES, and Master System with Mesen

Mesen 2 runs all three, and also accepts any `.nes` file whatever its name. FinalBurn Neo also runs NES, but only as sets from its DAT with No-Intro names, so it was not used for that. Mesen has no Homebrew formula. The macOS release from GitHub (2.1.1, Apple Silicon) goes in `/Applications`. Its settings are `~/Library/Application Support/Mesen2/settings.json`, written on the first run by a setup window that has to be clicked through once. It extracts `MesenCore.dylib` from its bundle there on every launch, so the core cannot be patched alone.

Mesen reads the pads through the GameController framework, not SDL. The framework names the buttons by their label: B (bottom) is `buttonB` and A (right) is `buttonA`. Mesen's key code is `0x1000 + 0x100 × pad + element`, with A 0, B 1, X 2, Y 3, L 4, R 5, Start 6, Select 7, D-pad 8 to 11, ZL 12, ZR 13, and the left stick 16 to 19. Its Xbox preset leaves Select unmapped and swaps A and B, so ports 1 and 2 of each system have a manual mapping: the face and shoulder buttons by label, D-pad in Mapping1, and the left stick in Mapping2. On Master System, Mesen's B is button 1 and A is button 2, which puts button 1 on B and button 2 on A, in the order of the real pad. Home never reaches the framework, so it does nothing in Mesen. Rumble goes through CoreHaptics; none of these systems uses it.

Mesen numbers the pads in the order the framework lists them when it starts, and with two pads on the framework lists the last one switched on first. Player 1 in Mesen is therefore the pad switched on last, the opposite of the SDL emulators. That order stays: swapping the ports before each launch was weighed and turned down. With one pad on, it is player 1.

Mesen becomes the active app when Nostalgia starts it, so the pads reach it without a background setting; it does not set `shouldMonitorBackgroundEvents`. Full screen is macOS's own and fills the monitor that holds the restored window, which on the built-in display leaves out the notch area. The window size is the one Mesen saved.

## Nintendo 64 choices

Mupen64Plus 2.6.0 from Homebrew, with the Rice video plugin. Glide64mk2 was tried and not kept. Both controllers always have a Mem Pak, so saves on the controller pak work and rumble is off. The pad mapping puts N64 A on B, N64 B on Y, the C buttons on the right stick, and Z on ZL; Home on pad 1 quits. The config is in `~/Library/Application Support/Mupen64Plus/mupen64plus.cfg`.

## Mega Drive with BlastEm

BlastEm 1.0.0 reads the pads through SDL, like Mupen64Plus and FinalBurn Neo. Genesis Plus GX was weighed and has no standalone macOS build; ares runs the Mega Drive too, but as a larger multi-system application. Homebrew's BlastEm always opens its window on the menu bar display, so a local build reads `SDL_VIDEO_WINDOW_POS`:

```
mkdir -p ~/.local/src/blastem
curl -L https://www.retrodev.com/repos/blastem/archive/v1.0.0.tar.gz | tar -xz -C ~/.local/src/blastem --strip-components 1
cd ~/.local/src/blastem    # git init, commit, then the local patch commit on top
PKG_CONFIG_PATH=/opt/homebrew/opt/sdl2-compat/lib/pkgconfig:/opt/homebrew/opt/glew/lib/pkgconfig make blastem -j$(sysctl -n hw.ncpu)
cp /opt/homebrew/Cellar/blastem/1.0.0/libexec/{menu.bin,tmss.md} .
```

The local commit "Open the SDL2 window at SDL_VIDEO_WINDOW_POS when it is set" patches `window_setup` in `render_sdl.c`. `menu.bin` and `tmss.md` need the vasm assembler to build, so they come from `brew install blastem`, which also brings `glew` and `sdl2-compat`. Leave out `HOST_ZLIB=1`: macOS has no `zlib.pc`, and the bundled zlib builds. BlastEm reads `default.cfg`, `rom.db`, the shaders, and `menu.bin` from the folder its executable runs from, so `~/.local/bin/blastem` is a two-line script that `exec`s the build, not a symbolic link; through a link it misses the shaders and the ROM database. The archive's checksum changed upstream after Homebrew recorded it; `.hg_archival.txt` names the `v1.0.0` tag's node, `2b2a182f4522`.

The config is `~/.config/blastem/blastem.cfg`, a copy of `default.cfg` with the `default` pad block remapped. BlastEm picks a pad's block by joystick index, then GUID, then controller type, then `default`, and these pads match none before `default`. Its bundled `gamecontrollerdb.txt` has Switch Pro entries with the old SDL numbering, but their GUIDs differ from what SDL3 reports for these pads, so SDL's own mapping stays and the buttons go by name. The layout is the one Nintendo Switch Online uses for the Mega Drive: Y, B, A are A, B, C; L, X, R are X, Y, Z; − is Mode, + is Start, and Home quits. The left stick moves like the D-pad. The default bindings for speed on ZL and ZR and a save state on L3 are gone. The `video` block has `vsync on` and the `audio` block `buffer 2048`, with `sync_source audio` left as it was. Without vsync, the Mega Drive's 59.92 frames a second on a 60 Hz monitor showed a small, regular stutter in scrolling. With it, the picture is smooth, but a 512-sample buffer runs dry while each frame waits for the monitor, and even at 2048 the sound does not start with the game: pausing with Esc and going back starts it. `sync_source video` stuttered badly on the Sony PVM, and `audio_thread` left a black screen and a BlastEm that had to be force quit. Player 1 is the pad switched on first. Saves are in `~/.local/share/blastem/<rom>`.

BlastEm exits 0 on SIGTERM and does not write `-f` back; `-f` flips the `fullscreen` setting in the config, which is off, so it means full screen. Full screen is desktop full screen, at layer 0. BlastEm recognises an interleaved `.smd` only when byte 1 of its header is `03`; some games had other headers and opened black, titled UNKNOWN. They were converted once to `.md` in OpenEmu's folder, with the originals kept beside them as `.smd.bak`.

## Saturn with Ymir

Ymir 0.4.1 is the macOS release from GitHub, in `/Applications/Ymir.app`. It reads OpenEmu's discs as they are: a `.cue` with an `.iso` or `.bin` data track and MP3 audio tracks. MP3 tracks came in 0.4; Mednafen, the other accurate choice, reads none, and Yabause and Kronos are less accurate. Saturn lists `.cue`, `.chd`, `.ccd`, and `.mds`, so the tracks a cue names are not games of their own.

Ymir always gets `-u`. Without it the first start asks where to keep the profile; with it the profile is `~/Library/Application Support/StrikerX3/Ymir`. The BIOS files `mpr-17933.bin` and `sega_101.bin` are copied there into `roms/ipl` from OpenEmu's BIOS folder, and Ymir picks the one that matches the disc's region.

Ymir reads the pads through SDL3, built into its executable, and takes `SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1` like the command-line emulators. Its own default mapping is already the layout above: Y, B, A are A, B, C; L, X, R are X, Y, Z; ZL and ZR are the Saturn's L and R. Port 2 is set to a Control Pad. Ymir drops a Home binding for its Exit hotkey when it saves `Ymir.toml`, so Home does nothing there.

Ymir ignores SIGTERM and SIGINT and quits as an application, as Mesen does. `-f` turns `Video.FullScreen` on and is saved, so every launch writes `FullScreen` into `Ymir.toml`. Full screen goes to the display named in `Video.FullScreenDisplay`: its `Name`, which is the monitor's name, and its top-left corner as `X` and `Y`, in the same coordinates as `SDL_VIDEO_WINDOW_POS`.
