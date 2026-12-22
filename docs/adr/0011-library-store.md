# Library store

Nostalgia keeps its library in `Application Support/Nostalgia/Library.json`: one entry per game with the boot file's path, the system, the title, the full arcade name, the year, developer, publisher, genre, the path of the cover image, and Last Played. Opening the app reads only this file, so the list, its columns, and the covers are there at once; the folders are synced in the background after that. Matching every game against DuckStation, OpenVGDB, and Wikidata after each scan took seconds on every launch, while the covers, read from a cache, showed immediately.

A JSON file was chosen over SQLite: a library of a few thousand games reads in milliseconds, and nothing queries it but the app itself. A file in another format version is not read, and the app rebuilds the library as on a first launch.

## Sync and Rebuild

Sync Library is a button in the toolbar of Settings and Rebuild Library… is in its Advanced pane; see [0012](0012-settings.md).

- **Sync Library** scans the folders, adds the games that are not in the library yet, and looks up the details and cover of those games only. It removes the games whose file is gone, deleted, renamed, or moved out of the folders. Every other game is left as it is, edits included. The game is its path, so a renamed file is a new game. The Library menu's Sync Library, ⌘R, runs it too. Adding or removing a folder, and an emulator's Restore Default Folders scan only that emulator's folders, and the other emulators' games stay as they are.
- **Rebuild Library…** asks first, then scans the folders and looks up every game from the start. The user's edits are lost; that is what Rebuild is for. Covers the user chose are deleted with them. Last Played stays.

A launch that opens a saved library syncs it once, a second after the window appears, so the list is shown with its selection in view first. Only the games not in the library yet are looked up, so with nothing new it matches no source. Sync automatically at launch, in General, turns it off; it is on at first. Unlike a sync the user asks for, this one keeps the games of a folder that can't be read, such as one on a disk that is not connected: nobody asked for it, and dropping them would lose their edits and Last Played.

The date and time of the last sync are kept in the app's defaults, written when a scan of every emulator's folders ends, by a sync or a rebuild. A sync of one emulator's folders leaves them as they are. A game edited or played during a scan keeps the change.

A launch with no library file runs a rebuild; on the first launch that waits for setup to end, see [0013](0013-setup.md). Last Played, which used to live in the app's defaults, is read from there when a game enters the library.

The details come from the local sources and the cached snapshots first, then from the network, as in [0005](0005-covers.md). The covers start right after the local details and are found while the network ones come in: a cover is matched on the title, and waiting for Wikidata left the first launch without a cover for minutes. Wikidata is asked for three systems at a time, since its query service takes only a few queries at once from one client. The covers are found four at a time, since each Libretro image is its own request, and the file of each one is written to the library. Sync and Rebuild are disabled while one is running.

## Status bar

The status bar under the list shows the number of games on the left and the library's update on the right: Scanning folders…, Updating details and covers… with the covers found so far, Updating game details…, or Finding covers… with a count. A small spinner sits before that text while any work runs in the background, a Look Up Again of one field included, and keeps the bar at the same height. With no update running the right side shows Playing with the game's title until its emulator quits, and is otherwise empty. Playing was taken out once, since Play already shows a game running, and came back because Play doesn't say which one. Ready was shown there at first too and stays out. The count used to share the left side with the update, which hid it while the library updated.

The Wikidata snapshots no longer refresh on their own every 30 days at launch. They are checked only when a sync, a rebuild, or Look Up Again needs them.

## Editing

The title, Year, Developer, Publisher, Genre, and the cover can be edited in the inspector; see [0004](0004-inspector-and-accent.md). An edit is saved to the library at once. Editing the title changes only the name Nostalgia shows: the file is not renamed, since FinalBurn Neo and MAME load an arcade set by its file name. An empty title is ignored, an empty detail becomes unknown, and a year that is not a number leaves the year as it was.

Look Up Again, after a value on hover, looks up that one field of that one game the way a rebuild would. The title goes back to the one the scan gives. The details and the cover are matched on the current title, so correcting a title can find a better match. On the cover it steps through every cover the sources have for the title instead: the preferred one of each source first, OpenVGDB's then Libretro's, then the other releases in OpenVGDB and the other files in Libretro, in the order a rebuild ranks them. An image identical to the one shown is skipped, after the last one comes the preferred cover again, and a cover chosen by the user goes back to the preferred one. A source with nothing for that field leaves it unknown.

A cover the user chooses is copied into `Covers/Custom`, so it stays when the original moves, and is deleted when it is replaced or the library is rebuilt. Reset Nostalgia… in Settings deletes the whole library folder with every setting; see [0012](0012-settings.md).
