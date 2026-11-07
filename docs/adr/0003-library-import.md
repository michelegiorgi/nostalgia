# Library import

Game folders come from the emulators' own config, then the user can edit them. DuckStation contributes `RecursivePaths`, PCSX2 its game-list paths, Flycast `Dreamcast.ContentPath`, and Dolphin its ISO paths. Mupen64Plus keeps no game folder, so Nintendo 64 starts with OpenEmu's `Game Library/roms/Nintendo 64` when that folder exists. A Nintendo 64 game is a `.z64`, `.n64`, or `.v64` file. Flycast separates paths with semicolons, so a full-line `#` or `;` is a comment and a semicolon mid-line is not.

A game is a boot file. Sibling tracks (`.bin`, `.raw`) stay out of the list. The visible title is the filename without its extension.

Wii is a Dolphin system even when its folder is empty. It is the sibling directory named `Wii` next to a Dolphin path whose last component is `GameCube`.

More systems are expected, so the system filter is a menu labeled System, with All systems plus each system. Segmented tabs were the first UI and were rejected for that reason. Where the menu sits is in [0008-title-bar.md](0008-title-bar.md).
