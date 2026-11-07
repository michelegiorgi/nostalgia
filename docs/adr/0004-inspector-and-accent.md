# Inspector and accent

The selected game is summarized in a trailing inspector that runs the full height of the window, using the system glass. Switching that glass to the clear style only lightened it, and that change was reverted. Leave the glass on the system default.

The inspector has no Play button; Play lives in the toolbar. Its two actions are small round icons after a value. Show in Finder is a small `magnifyingglass.circle.fill` right after the file name, in the secondary color, with Show in Finder as its tooltip, as in Safari's downloads list. A bordered button under the details took a row of its own and was removed. Emulator, on a last row of its own, names the application that starts the game and has `arrow.up.forward.circle.fill` after it, tooltip Open followed by the name. It opens the emulator alone, as a double click in the Finder would: no game, no arguments, and none of the display settings a launch writes. It does not turn Play into Stop and does not change Last Played.

A vertical 1px `Divider` sits on the inspector's leading edge, the same separator as the one above the status bar, for the full height of the window.

The accent color is the macOS system accent. There is no `AccentColor` asset and no `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME`. A missing emulator stays red; that color marks the error, not the accent.
