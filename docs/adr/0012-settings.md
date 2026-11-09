# Settings

Settings is a window with a sidebar, as Xcode's and System Settings are. General comes first, then an Emulators section with one entry per emulator, each with its application's icon, or a terminal for a command-line emulator and one that isn't found. A single scrolling form with every emulator one after the other was replaced because it grew with each new emulator.

The pane's name is the window's title, large in a unified toolbar, after a back and forward pair (`chevron.left`, `chevron.right`) as in Xcode's settings. The pair walks the panes opened since Settings appeared; choosing a pane in the sidebar drops the panes ahead, as a browser does. The Settings scene gives its window the preference toolbar style, which keeps the title small and centered and puts the pair on a row under it; `.windowToolbarStyle(.unified)` on the scene did not change that. The window's `toolbarStyle` is set to unified from inside the view, again on every update, since SwiftUI sets it back when the panes change.

General holds what acts on the whole library: Sync Library and Rebuild Library…, each with a line under it saying what it does; see [0011](0011-library-store.md). Under Window, Restore Default View shows the list again, puts the window back to 1039 by 655 points centered on its screen, and returns the list to its first columns, order, widths, and sorting by Game. It asks nothing first, since it touches no data.

An emulator's pane has three groups:

- **Main**: a Use <emulator> checkbox, then the application, or program, with Choose… and Default. An emulator turned off hides its games from the list and the grid, and its systems from the system filter. Its games stay in the library with their edits, and a sync still scans its folders, so turning it back on shows them as they were.
- **Folders**: its systems' folders, with Add Folder… and a remove button on each.
- **Reset**: Reread Folders, which replaces only that emulator's folders with the ones its configuration names, or OpenEmu's for Mupen64Plus, Mesen, BlastEm, and Ymir, which keep none, then syncs. The other emulators' folders and every application path stay. It replaced one Reread from the emulators button for all of them, which also reset folders added by hand to other emulators.
