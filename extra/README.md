# Personal setup (out of scope)

> **This is not part of Nostalgia.** This folder holds what one Mac needs to run its emulators: how they are installed, patched, and configured, and the tools used to map its pads. Nostalgia does not depend on any of it, and the README and the ADRs do not describe it. What Nostalgia itself expects from each emulator is in [docs/adr/0010-command-line-emulators.md](../docs/adr/0010-command-line-emulators.md).

| File | What it is |
|---|---|
| `pads.c` | SDL probe for the pads: names, rest values, button indices, presses, rumble |
| `gamepads.swift` | The same probe through Apple's GameController framework |
| `blastem/window-at-sdl-video-window-pos.patch` | BlastEm patch that opens the window, and full screen, on the chosen monitor |
| `blastem/start-audio-after-first-buffer.patch` | BlastEm patch that starts the sound with the game |
| `fbneo/window-at-sdl-video-window-pos.patch` | FinalBurn Neo patch that opens the window, and full screen, on the chosen monitor |
| `fbneo/cpu-speed-from-fbneo-ini.patch` | FinalBurn Neo patch that reads the emulated CPU speed from `fbneo.ini` |

The patches are the local commits in `~/.local/src`, exported with `git format-patch`; apply them with `git am`.

The patches are not covered by Nostalgia's license: each one changes its emulator's code, and stays under the license of that project.

## The machine

- Displays, in `NSScreen.screens` order: the built-in Retina display (with the menu bar, 120 Hz), a Dell UP2715K (60 Hz), and a Sony PVM (800 by 600, 60 Hz).
- The games are in OpenEmu's `Game Library/roms/<system>` folders, kept after OpenEmu was dropped.
  `Scripts/verify.swift` reads them with `NOSTALGIA_ROMS="$HOME/Library/Application Support/OpenEmu/Game Library/roms"`.
- Local builds live in `~/.local/src`, with launchers in `~/.local/bin`.

## The pads

Two 8BitDo SN30 Pro pads stay in Switch mode, because rumble works there and not in macOS mode. In Switch mode they report the Nintendo Switch Pro Controller IDs (vendor `057E`, product `2009`), and macOS's game controller driver claims them. OpenEmu reads raw HID, so it listed both pads and got no input from either; that is why it went. An emulator that reads pads through SDL, or through Apple's GameController framework, works in Switch mode with rumble.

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

Mapping the pads for a new emulator:

1. Run `extra/pads.c` outside the sandbox, or `swift extra/gamepads.swift 30 -b` for an emulator that reads the pads through Apple's GameController framework. It prints the name, the rest values, and the index behind each button. `pads 20` logs presses with the joystick number of each pad, and `pads -r` sends three rumble pulses. Rest values that are not centred hold a button down in the game, and the game then sees no new press.
2. Write the manual mapping, start a game, and read the emulator's log for the manual config and rumble. Rumble only shows in games that support it. Nintendo 64 games from before the Rumble Pak never ask for it.
3. Launch it from a shell in the background, as Nostalgia does, and check the pads still answer.

The layout on six-button systems is the one Nintendo Switch Online uses for the Mega Drive: Y, B, A are A, B, C; L, X, R are X, Y, Z.

## Nintendo 64 with Mupen64Plus

Mupen64Plus 2.6.0 from Homebrew (`brew install mupen64plus`), with the Rice video plugin. Glide64mk2 was tried and not kept. Both controllers always have a Mem Pak, so saves on the controller pak work and rumble is off. The pad mapping puts N64 A on B, N64 B on Y, the C buttons on the right stick, and Z on ZL; Home on pad 1 quits. The config is in `~/Library/Application Support/Mupen64Plus/mupen64plus.cfg`.

## Arcade with FinalBurn Neo

FinalBurn Neo has no Homebrew formula and no current macOS release; its own macOS app (`fbn-mac`) has no joystick support. The SDL2 port in the main repository is built from source:

```
git clone https://github.com/finalburnneo/FBNeo.git ~/.local/src/FBNeo
brew install sdl2_image
cd ~/.local/src/FBNeo && make sdl2 -j$(sysctl -n hw.ncpu)
ln -s ~/.local/src/FBNeo/fbneo ~/.local/bin/fbneo
~/.local/bin/fbneo -dat
```

Run `make sdl2` from the top makefile, not `make -f makefile.sdl2`, which skips generating the driver list. On a fresh clone the first `-j` run can stop on `driverlist.h` because `src/dep/generated` did not exist yet; run it again. Run `fbneo -dat` again after an update.

Two local commits sit on top, saved here in `fbneo/`. "Open the SDL2 window at SDL_VIDEO_WINDOW_POS when it is set" patches `src/intf/video/sdl/vid_sdl2.cpp` so the window opens at that point and is not re-centred afterwards. "Read the emulated CPU speed from nCpuSpeedPercent in fbneo.ini" patches `src/burner/sdl/`: the SDL port has no way to set `nBurnCPUSpeedAdjust`, which the Windows build offers in its menu. `nCpuSpeedPercent` in `fbneo.ini` is the clock in percent, from 100 to 400, and 0 leaves each game as its board ran it. It is applied after the driver starts, since the driver resets it there, and never lowers a driver's own raise (a few Neo Geo sets start at 0x10a). It is set to 200 here: some games slow down in busy scenes on the real board, and FinalBurn Neo reproduces it; at twice the clock that slowdown goes, while the games still run at the board's frame rate. Update with `git pull --rebase` so the commits stay on top, then rebuild.

The ROM folder is `szAppRomPaths[0]` in `~/Library/Application Support/fbneo/config/fbneo.ini`, set to OpenEmu's `Game Library/roms/Arcade/`. FinalBurn Neo writes its defaults there the first time a game fails to load.

FinalBurn Neo maps the pads itself through SDL's game controller layer: Select is coin, Start is start, B, A, Y, and X are buttons 1 to 4, and the left stick and the D-pad move. It resolves those buttons only for the pads that are on at that moment, and on the first launch of a game it saves the mapping in `config/games/<set>.ini` and keeps it from then on. A game first started with one pad gets player 2 on raw buttons 6 and 7 (Start and L3). The first launch of each game is made with both pads on; a game that got the wrong mapping is fixed by deleting its `.ini`.

## Arcade with MAME

MAME 0.289 from Homebrew (`brew install mame`), set up with its own pads before Nostalgia used it. `~/.mame/mame.ini` holds `background_input 1`. Its `screen0` is the built-in display, then the Dell.

## NES, SNES, and Master System with Mesen

Mesen 2.1.1 (Apple Silicon), the macOS release from GitHub, in `/Applications`. Its settings are `~/Library/Application Support/Mesen2/settings.json`, written on the first run by a setup window that has to be clicked through once.

Mesen reads the pads through the GameController framework, which names the buttons by their label: B (bottom) is `buttonB` and A (right) is `buttonA`. Mesen's key code is `0x1000 + 0x100 × pad + element`, with A 0, B 1, X 2, Y 3, L 4, R 5, Start 6, Select 7, D-pad 8 to 11, ZL 12, ZR 13, and the left stick 16 to 19. Its Xbox preset leaves Select unmapped and swaps A and B, so ports 1 and 2 of each system have a manual mapping: the face and shoulder buttons by label, D-pad in Mapping1, and the left stick in Mapping2. On Master System, Mesen's B is button 1 and A is button 2, which puts button 1 on B and button 2 on A, in the order of the real pad. Home never reaches the framework, so it does nothing in Mesen. Rumble goes through CoreHaptics; none of these systems uses it.

Mesen numbers the pads in the order the framework lists them when it starts, and with two pads on the framework lists the last one switched on first. Player 1 in Mesen is therefore the pad switched on last, the opposite of the SDL emulators. That order stays: swapping the ports before each launch was weighed and turned down. With one pad on, it is player 1.

## Mega Drive with BlastEm

BlastEm 1.0.0 is built from source with two local patches, using files from Homebrew's `blastem`:

```
mkdir -p ~/.local/src/blastem
curl -L https://www.retrodev.com/repos/blastem/archive/v1.0.0.tar.gz | tar -xz -C ~/.local/src/blastem --strip-components 1
cd ~/.local/src/blastem    # git init, commit, then the two local patch commits on top
PKG_CONFIG_PATH=/opt/homebrew/opt/sdl2-compat/lib/pkgconfig:/opt/homebrew/opt/glew/lib/pkgconfig make blastem -j$(sysctl -n hw.ncpu)
cp /opt/homebrew/Cellar/blastem/1.0.0/libexec/{menu.bin,tmss.md} .
```

`menu.bin` and `tmss.md` need the vasm assembler to build, so they come from `brew install blastem`, which also brings `glew` and `sdl2-compat`. Leave out `HOST_ZLIB=1`: macOS has no `zlib.pc`, and the bundled zlib builds. BlastEm reads `default.cfg`, `rom.db`, the shaders, and `menu.bin` from the folder its executable runs from, so `~/.local/bin/blastem` is a two-line script that `exec`s the build, not a symbolic link; through a link it misses the shaders and the ROM database. The archive's checksum changed upstream after Homebrew recorded it; `.hg_archival.txt` names the `v1.0.0` tag's node, `2b2a182f4522`.

The local commits, both in `render_sdl.c` and saved here in `blastem/`:

- "Open the SDL2 window at SDL_VIDEO_WINDOW_POS when it is set" patches `window_setup`. Stock BlastEm always opens on the menu bar display.
- "Start SDL audio once every source has a buffer" moves the start of the audio device from `render_audio_created` to `render_do_audio_ready`. Started when the sources are created, its first callback waited about a second on the emulator, and in full screen on a display other than the main one the sound stayed off until a pause with Esc, even though BlastEm was mixing it.

The config is `~/.config/blastem/blastem.cfg`, a copy of `default.cfg` with the `default` pad block remapped. BlastEm picks a pad's block by joystick index, then GUID, then controller type, then `default`, and these pads match none before `default`. Its bundled `gamecontrollerdb.txt` has Switch Pro entries with the old SDL numbering, but their GUIDs differ from what SDL3 reports for these pads, so SDL's own mapping stays and the buttons go by name. The layout is the six-button one above; − is Mode, + is Start, and Home quits. The left stick moves like the D-pad. The default bindings for speed on ZL and ZR and a save state on L3 are gone. Player 1 is the pad switched on first. Saves are in `~/.local/share/blastem/<rom>`.

The `video` block has `vsync on` and the `audio` block `buffer 2048`, with `sync_source audio` left as it was. Without vsync, the Mega Drive's 59.92 frames a second on a 60 Hz monitor showed a small, regular stutter in scrolling. With it, the picture is smooth, but a 512-sample buffer runs dry while each frame waits for the monitor. `sync_source video` stuttered badly on the Sony PVM, and `audio_thread` left a black screen and a BlastEm that had to be force quit.

## Saturn with Ymir

Ymir 0.4.1, the macOS release from GitHub, in `/Applications/Ymir.app`. Its profile is `~/Library/Application Support/StrikerX3/Ymir`.

Ymir's own default mapping is already the six-button layout above, with ZL and ZR as the Saturn's L and R. Port 2 is set to a Control Pad. Ymir drops a Home binding for its Exit hotkey when it saves `Ymir.toml`, so Home does nothing there.
