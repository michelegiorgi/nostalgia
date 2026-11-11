# Covers

A cover is looked up when a game enters the library, by a sync or a rebuild, and the path of its image is kept in the library; see [0011](0011-library-store.md). The inspector and the grid read that file. The first source that has one wins.

OpenEmu's `Library.storedata` matches the game's filename to the ROM location and uses the local artwork file when that row has one. Arcade skips it: OpenEmu's art for an arcade set is the title screen from `clobber/arcade-titles`, and the cover is the flyer in Libretro's `FBNeo_-_Arcade_Games`. OpenVGDB is next, for PlayStation, GameCube, and Wii only: an exact filename, then the same title with the parenthetical groups removed, preferring the region named in the filename and otherwise Europe, Italy, then USA. PlayStation 2 and Dreamcast are not in that database.

Otherwise the image is the Libretro named box art for that system, fetched once and cached under Application Support/Nostalgia/Covers. A miss keeps the placeholder. The whole thumbnail repositories are not downloaded, only the list of file names in each repository's `Named_Boxarts` folder: two calls to GitHub's tree API per system, cached under Covers/Index for 30 days. A file with the game's exact name wins, written as Libretro writes it, with each of `&*/:`<>?\|"` as an underscore, so "First Name / Second-Name" finds "First Name _ Second-Name.png"; otherwise the file with the same title once tags, versions, and punctuation are dropped and a trailing ", The" is moved to the front, preferring the region named in the filename and otherwise Europe, Italy, then USA, and never a demo or prototype. Asking for the exact Redump name alone lost every cover once the files were renamed to plain titles, and Dreamcast games, named that way from the start, never had one. Without the list, the exact name is still tried.

The same title key matches OpenVGDB, so "The Some Game - The Subtitle" finds "Some Game, The - The Subtitle".

The name shown in the inspector and the grid is the file name without its extension, as in the list. The catalog title used to replace it, and the grid dropped the tags in parentheses; both were removed so a renamed file reads as the user named it. Arcade is the exception, titled by FinalBurn Neo's name for the set; see [0003](0003-library-import.md).

## Details

The inspector shows its details in two columns of equal width, in pairs: System and Year, Developer and Publisher, Genre and Last Played, File and Format, then Emulator on its own; see [0004](0004-inspector-and-accent.md). The label is Year, as in the list, not Released. A detail that isn't known shows a dash, so the others keep their place from game to game. Each detail can also be a column in the list; see [0008](0008-title-bar.md). The OpenEmu or OpenVGDB description was removed: it was there for almost no game. Genre was removed once as unwanted and came back with the two-column inspector, as the one detail every source has. Players, region, series, director, composer, and age rating were weighed for that place: players come as counts from DuckStation and only as single or multiplayer from Wikidata, region is lost when a file is renamed to its title, and the rest are missing for a quarter of the games or more.

Last Played is the date Nostalgia last started the game, saved by file path in the app's defaults and written once the emulator has been opened. It reads as a relative date, such as yesterday or 2 hours ago, and Never before the first launch.

The details are looked up when a game enters the library, by a sync or a rebuild, not on selection, so the year column can sort; they are kept in the library and can be edited, see [0011](0011-library-store.md). Each field comes from the first source that has it:

1. A TOSEC year in the file name, such as `(2000)`.
2. For PlayStation, DuckStation's `gamedb.yaml` inside the installed app, by name and save name. For Arcade, the year and the manufacturer, as publisher, from FinalBurn Neo's DATs, or from `mame -listxml` for a MAME game.
3. OpenVGDB, for PlayStation, Nintendo 64, GameCube, Wii, NES, SNES, Master System, Mega Drive, and Saturn.
4. Wikidata, for whatever is still missing: every game with that platform, fetched with five SPARQL queries per system (titles and aliases, release dates, developers, publishers, genres), matched on English, Italian, and `mul` labels and aliases, and cached under Application Support/Nostalgia/Details for 30 days, checked only by a sync, a rebuild, or Look Up Again. A snapshot written before genres were fetched is replaced at once rather than after 30 days. All five queries must answer, each with one retry, or the old snapshot stays; the endpoint sometimes returns an empty body. Labels in `mul` alone were missed at first. A developer or publisher shows at most two names.

The local sources and the cached snapshot fill the details first; the network fills the rest. A Wikidata date qualified with the system wins over an unqualified one, which wins over one for another platform, and only years in the system's lifetime count. A title like "Some Game III - The Subtitle" falls back to the part before " - " only when that game's year is in the system's lifetime, so a PlayStation 2 sequel does not take the first PlayStation game's details. Libretro's database was tried first and has a year for almost none of these systems.

The year is the one for that release when the source knows the region, as DuckStation and OpenVGDB do, and the first release otherwise. The names are written as each source writes them.

A genre shows at most two names, joined as DuckStation writes them, as in Action / Platformer. OpenVGDB's "action,adventure" becomes Action / Adventure, and Wikidata's "racing video game" becomes Racing. From Wikidata only values that are a video game genre count: a game can be survival horror there, and also a zombie video game, which is a theme.
