# Covers

A cover is loaded when a game is selected, or when its cell is on screen in the grid, not for the whole library. The first source that has one wins.

OpenEmu's `Library.storedata` matches the game's filename to the ROM location and uses the local artwork file when that row has one. OpenVGDB is next, for PlayStation, GameCube, and Wii only: an exact filename, then the same title with the parenthetical groups removed, preferring the region named in the filename and otherwise Europe, Italy, then USA. PlayStation 2 and Dreamcast are not in that database.

Otherwise the image is the Libretro named box art for that system, fetched once and cached under Application Support/Nostalgia/Covers. A miss keeps the placeholder. The whole thumbnail repositories are not downloaded.
