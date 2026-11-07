# Command-line emulators

OpenEmu is not used. Each system it ran (Nintendo 64, then SNES, NES, Saturn, Neo Geo, and the rest) gets its own emulator, set up for the pads and then added to Nostalgia. Most of those emulators are command-line programs, so Nostalgia runs them itself as child processes (see [0002-launch-commands.md](0002-launch-commands.md)). Wrapping each one in a small `.app` only to call the executable was rejected as an extra app to build and keep. Mupen64Plus for Nintendo 64 was the first one.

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
2. Run `Scripts/pads.c` outside the sandbox. It prints the name, the rest values, and the index behind each button. `pads 20` logs presses with the joystick number of each pad, and `pads -r` sends three rumble pulses. Rest values that are not centred hold a button down in the game, and the game then sees no new press.
3. Write the manual mapping, start a game, and read the emulator's log for the manual config and rumble. Rumble only shows in games that support it. Nintendo 64 games from before the Rumble Pak never ask for it.
4. Diff the config file before and after runs with each flag Nostalgia might pass. Mupen64Plus writes `--gfx`, `--windowed`, `--fullscreen`, and `--resolution` back into `mupen64plus.cfg` when it exits. A flag that persists is either passed on every launch or never passed.
5. Send SIGTERM to a running game. It has to exit 0 and keep its saves, because that is Stop. Mupen64Plus ignores SIGINT.
6. Find how the emulator picks a monitor for full screen, then check where the window lands with `swift Scripts/windows.swift <pid>`. Do not use screenshots. A full-screen window is at layer 25 and matches the monitor's frame. For an SDL2 core, `SDL_VIDEO_WINDOW_POS` at the monitor's top-left plus a resolution equal to the monitor's size works, and `SDL_VIDEO_FULLSCREEN_DISPLAY` does not.
7. In Nostalgia, add the `Emulator` case (`isCommandLine`, `defaultLocations`) and the `GameSystem` case (title, boot extensions, Wikidata ID, years, libretro thumbnail repository, OpenVGDB system ID). Add `Launcher.commandLine` arguments for the emulator, and a default folder at OpenEmu's `Game Library/roms/<System>` in `ConfigImport`. Then add the expected count and arguments to `Scripts/verify.swift`.

Saved settings keep their folders, so a new system's folder shows up after Reread from the emulators, or after adding it in Settings. A missing emulator path is filled in at launch.

## Nintendo 64 choices

Mupen64Plus 2.6.0 from Homebrew, with the Rice video plugin. Glide64mk2 was tried and not kept. Both controllers always have a Mem Pak, so saves on the controller pak work and rumble is off. The pad mapping puts N64 A on B, N64 B on Y, the C buttons on the right stick, and Z on ZL; Home on pad 1 quits. The config is in `~/Library/Application Support/Mupen64Plus/mupen64plus.cfg`.
