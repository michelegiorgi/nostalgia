# Inspector and accent

The selected game is summarized in a trailing inspector that runs the full height of the window, using the system glass. Switching that glass to the clear style only lightened it, and that change was reverted. Leave the glass on the system default.

A vertical 1px `Divider` sits on the inspector's leading edge, the same separator as the one above the status bar, for the full height of the window.

The accent color is the macOS system accent. There is no `AccentColor` asset and no `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME`. A missing emulator stays red; that color marks the error, not the accent.
