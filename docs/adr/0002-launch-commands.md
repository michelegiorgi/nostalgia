# Launch commands

Every game starts through `/usr/bin/open`. `open` returns as soon as it has handed the app off, so a failure is only a non-zero exit, shown in an alert. The exact arguments live in `Launcher.swift`. The shapes below are deliberate; a future change that "simplifies" them reopens the bugs from the first playtest.

DuckStation and PCSX2 take `open -a App --args -- <disc>`. PCSX2 still cannot identify a `.cue` (it shows an image-type error). For PlayStation 2 only, a cue resolves to the first `FILE` entry that exists beside it, which on this library is the single-track `.bin`.

Flycast on macOS discards argv. The disc has to be the opened document, `open -a Flycast.app <disc>`, with no `--args`. Passing `--args` makes the Dock icon appear and the app quit.

Dolphin takes `open -a Dolphin.app --args --batch --exec=<disc>`. `--batch` hides the game list and leaves video and controllers alone. Leave out `-n`, `-fullscreen`, `-nofullscreen`, and `-nogui`.

Checking a launch change means reading the arguments. Starting a game is not the check.
