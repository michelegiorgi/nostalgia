# Covers

A cover is loaded when a game is selected, or when its cell is on screen in the grid, not for the whole library. The first source that has one wins.

OpenEmu's `Library.storedata` matches the game's filename to the ROM location and uses the local artwork file when that row has one. OpenVGDB is next, for PlayStation, GameCube, and Wii only: an exact filename, then the same title with the parenthetical groups removed, preferring the region named in the filename and otherwise Europe, Italy, then USA. PlayStation 2 and Dreamcast are not in that database.

Otherwise the image is the Libretro named box art for that system, fetched once and cached under Application Support/Nostalgia/Covers. A miss keeps the placeholder. The whole thumbnail repositories are not downloaded, only the list of file names in each repository's `Named_Boxarts` folder: two calls to GitHub's tree API per system, cached under Covers/Index for 30 days. A file with the game's exact name wins; otherwise the file with the same title once tags, versions, and punctuation are dropped and a trailing ", The" is moved to the front, preferring the region named in the filename and otherwise Europe, Italy, then USA, and never a demo or prototype. Asking for the exact Redump name alone lost every cover once the files were renamed to plain titles, and Dreamcast games, named that way from the start, never had one. Without the list, the exact name is still tried.

The same title key matches OpenVGDB, so "The Some Game - The Subtitle" finds "Some Game, The - The Subtitle".

The name shown in the inspector and the grid is the file name without its extension, as in the list. The catalog title used to replace it, and the grid dropped the tags in parentheses; both were removed so a renamed file reads as the user named it.

## Details

The inspector shows its details in two columns of equal width, in pairs: System and Year, Developer and Publisher, File and Format. The label is Year, as in the list, not Released. A detail that isn't known shows a dash, so the others keep their place from game to game. Each detail can also be a column in the list; see [0008](0008-title-bar.md). Genre and the OpenEmu or OpenVGDB description were removed: the description was there for almost no game, and genre was not wanted.

The details are looked up for the whole library after each scan, not on selection, so the year column can sort. Each field comes from the first source that has it:

1. A TOSEC year in the file name, such as `(2000)`.
2. For PlayStation, DuckStation's `gamedb.yaml` inside the installed app, by name and save name.
3. OpenVGDB, for PlayStation, GameCube, and Wii.
4. Wikidata, for whatever is still missing: every game with that platform, fetched with four SPARQL queries per system (titles and aliases, release dates, developers, publishers), matched on English, Italian, and `mul` labels and aliases, and cached under Application Support/Nostalgia/Details for 30 days. All four queries must answer, each with one retry, or the old snapshot stays; the endpoint sometimes returns an empty body. Labels in `mul` alone were missed at first. A developer or publisher shows at most two names.

The local sources and the cached snapshot fill the details first; the network fills the rest. A Wikidata date qualified with the system wins over an unqualified one, which wins over one for another platform, and only years in the system's lifetime count. A title like "Some Game III - The Subtitle" falls back to the part before " - " only when that game's year is in the system's lifetime, so a PlayStation 2 sequel does not take the first PlayStation game's details. Libretro's database was tried first and has a year for almost none of these systems.

The year is the one for that release when the source knows the region, as DuckStation and OpenVGDB do, and the first release otherwise. The names are written as each source writes them.
