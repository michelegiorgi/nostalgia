# Launch commands

Every game starts through `/usr/bin/open`. `open` returns as soon as it has handed the app off, so a failure is only a non-zero exit, shown in an alert. The exact arguments live in `Launcher.swift`. The shapes below are deliberate; a future change that "simplifies" them reopens the bugs from the first playtest.

DuckStation and PCSX2 take `open -a App --args -- <disc>`. PCSX2 still cannot identify a `.cue` (it shows an image-type error). For PlayStation 2 only, a cue resolves to the first `FILE` entry that exists beside it, which on this library is the single-track `.bin`.

Flycast on macOS discards argv. The disc has to be the opened document, `open -a Flycast.app <disc>`, with no `--args`. Passing `--args` makes the Dock icon appear and the app quit.

Dolphin in a window takes `open -a Dolphin.app --args --exec=<disc>`. Leave out `--batch`, `-n`, `-fullscreen`, `-nofullscreen`, and `-nogui`. The game is drawn in the main window: `[Display] RenderToMain` is set and `[Display] Fullscreen` is off. Full screen on a monitor takes `open -a Dolphin.app --args --batch --exec=<disc>`. `--batch` keeps the main window hidden. The render widget restores as a 640 by 480 window on the chosen monitor, and `[Display] Fullscreen` then fullscreens that widget, so only the game is on screen. `[Display] RenderToMain` is off for that launch. Video and controllers are left alone.

A caret beside Play chooses a window or full screen on a monitor. Window is the choice until it is changed. Full screen still goes through the same `open`. DuckStation and PCSX2 add `-fullscreen` before `--`. DuckStation's window origin is `[UI] MainWindowX` and `MainWindowY`; `[Main]` only holds `StartFullscreen`. PCSX2's saved geometry names the monitor. Dolphin's full screen adds `--batch` and does not pass `-fullscreen`. Its render widget geometry is a 640 by 480 window on the chosen monitor, and `[Display] Fullscreen` fullscreens that widget. No Accessibility prompt is involved. Flycast still takes no `--args`; `[window] fullscreen` and the window origin in `emu.cfg` name the monitor. Monitor 1 is the display with the menu bar. The menu shows each display's name after its number. Choosing window again turns those fullscreen settings off and draws a Dolphin game in the main window.

Checking a launch change means reading the arguments. Starting a game is not the check.

Stop is that same launch once it has succeeded. `open` has already returned, so there is no process to wait on or kill. The button remembers the emulator application and asks that application to quit. The Library menu's Play becomes Stop with it. When the application terminates, including when it is closed from the game, both return to Play. Stopping the game while the emulator application stays open leaves Stop showing: only the application quitting is visible.
