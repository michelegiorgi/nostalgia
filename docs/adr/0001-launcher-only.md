# Launcher only

Nostalgia lists the games already set up in DuckStation, PCSX2, Flycast, Dolphin, Mupen64Plus, FinalBurn Neo, MAME, Mesen, BlastEm, and Ymir and starts the selected one. BIOS, controllers, and per-game options stay in the original emulator. The reference is the simple side of MAMEFrontend: one list, one launch action, not a second place to configure the emulator. The one file Nostalgia writes into a game folder is a game dragged onto the window; see [0015](0015-drop-import.md).

The app targets macOS 15, uses SwiftUI, and takes no third-party packages. It is not sandboxed, because it has to read the emulators' configuration and game folders.

Nostalgia has one window. It is a SwiftUI `Window`, not a `WindowGroup`, so there is no New Window, and the File menu's New items are removed. Closing the window quits the app, even while Settings is open. An emulator already started keeps running.
