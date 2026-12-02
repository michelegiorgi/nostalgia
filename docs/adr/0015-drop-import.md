# Drop import

Games dragged onto the window are added to the library: Nostalgia recognises the system of each one and puts its files in a folder of that system's emulator, then syncs. This is the one place Nostalgia writes into a game folder; the rest of [0001](0001-launcher-only.md) stays as it is.

## Recognising a game

`RomIdentifier` reads each file, or each file in a dropped folder, and returns the boot file, its systems, and the files that go with it. It reads a few bytes at fixed places and nothing is decompressed, because Nostalgia takes no third-party packages and some formats would need their codecs.

- An extension only one system uses is that system: `.z64`, `.n64`, and `.v64` for Nintendo 64, `.nes`, `.sfc` and `.smc`, `.sms`, `.md`, `.gen`, and `.smd`, `.pbp` for PlayStation, `.gdi` and `.cdi` for Dreamcast, `.ccd` and `.mds` for Saturn, `.wbfs` and `.wad` for Wii.
- A `.bin` is a Mega Drive cartridge when its header at `0x100` says SEGA. Otherwise it is a disc track and belongs to its cue.
- A cue's first data track, or an `.iso`, is read as a disc, in 2048-byte sectors or raw 2352-byte ones as its sync bytes say. SEGA SEGASATURN in the first sector is Saturn, SEGA SEGAKATANA is Dreamcast. Otherwise its ISO 9660 root holds a `SYSTEM.CNF`, where a `BOOT2` line is PlayStation 2 and a `BOOT` line is PlayStation.
- GameCube and Wii discs carry a magic word at `0x1C` and `0x18`; WIA and RVZ keep a copy of that header at `0x58`, a CISO at `0x8000`, and a GCZ says Wii in its sub-type.
- A CHD says GD-ROM, which is Dreamcast, or DVD, which is PlayStation 2, in its metadata. For a CD it says only the mode of the first track: Mode 1 is Saturn, Mode 2 PlayStation or PlayStation 2, and the sectors that would tell those apart are compressed.
- A `.zip` or `.7z` is an Arcade set, for FinalBurn Neo when its list knows the name, then for MAME. A zip that holds a console game is not a set, and nothing here runs it zipped.
- An m3u is PlayStation, with the discs it lists.

A cue brings the tracks it names, a GDI its tracks, a `.ccd` its `.img` and `.sub`, an `.mds` its `.mdf`. A file another boot file names is not a game of its own. A BIOS set such as `neogeo.zip` is recognised as Arcade and goes in with the games, since they need it.

When the file leaves more than one system, Nostalgia asks which in a sheet, with the first one chosen. A file that is no boot file is left where it is; when nothing dropped is a game, an alert says so.

## Where it goes

A game whose emulator is turned off in Settings is left where it is, and the alert asks to turn that emulator on, with Open Settings. Otherwise a game goes in the first folder of its system that belongs to an emulator turned on, and an Arcade set in the first folder of the emulator whose list knows it. A system with no folder yet, as Nintendo 64 and Saturn start, asks for one with an open panel, and the folder is added to Settings.

A game of one file goes in the folder as it is. A game of several files goes in a folder named after its boot file, with its tracks where the boot file names them, and so does a Saturn disc, which [0003](0003-library-import.md) keeps in a folder of its own. The files are moved when they are on the same volume as the folder and copied when they are not, as the Finder does. Nothing is overwritten: a game whose file or folder is already there is left out, and a game half moved is moved back. A game already inside the folder stays where it is. Then the emulators that got games are synced. An alert lists the games that were left out, and says nothing when every game went in.

The whole window takes drops, inspector included. While files are over it, a mask in the window's background color covers the list or the grid, and not the inspector beside the list, with a dashed outline in the accent color and Drop Games Here. When the sync is done, the first of the games added, in the order of the list or the grid, is selected and scrolled into view; a search or a system filter that hides all of them is cleared first. A game that was already in its folder counts as added. The cover in the inspector takes an image as the cover and passes anything else on as a drop on the window; the mask hides while files are over the cover.

`Scripts/verify.swift` checks that every game in the library on this machine is recognised from its file alone, with one system.
