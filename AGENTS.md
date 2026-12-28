# Nostalgia

UI copy, the README, and commit subjects are English. A commit subject is only a few words about the work in that commit. The README is where the product is described.

## Reach for a decision

- Changing what Nostalgia is for: [docs/adr/0001-launcher-only.md](docs/adr/0001-launcher-only.md)
- Changing how a game starts: [docs/adr/0002-launch-commands.md](docs/adr/0002-launch-commands.md)
- Adding an emulator or a system: [docs/adr/0010-command-line-emulators.md](docs/adr/0010-command-line-emulators.md)
- Installing, patching, or configuring an emulator on this Mac, or mapping the pads: [extra/README.md](extra/README.md). The `extra` folder is out of scope for Nostalgia; keep it out of the README and the ADRs
- Working on the website or its intro video: it lives in its own repository, [nostalgia-website](https://github.com/michelegiorgi/nostalgia-website)
- Changing where games come from, which files count, or the system filter: [docs/adr/0003-library-import.md](docs/adr/0003-library-import.md)
- Changing the inspector, its separator, or the accent color: [docs/adr/0004-inspector-and-accent.md](docs/adr/0004-inspector-and-accent.md)
- Changing selection, search focus, or the arrow keys: [docs/adr/0007-list-focus.md](docs/adr/0007-list-focus.md)
- Changing the title bar, the search field, the system filter menu, the list header, or the list columns: [docs/adr/0008-title-bar.md](docs/adr/0008-title-bar.md)
- Changing covers, release years, or game details: [docs/adr/0005-covers.md](docs/adr/0005-covers.md)
- Changing how dropped games are recognised or where they go: [docs/adr/0015-drop-import.md](docs/adr/0015-drop-import.md)
- Changing what the library keeps, Sync, Rebuild, or editing a game: [docs/adr/0011-library-store.md](docs/adr/0011-library-store.md)
- Changing the Settings window or its panes: [docs/adr/0012-settings.md](docs/adr/0012-settings.md)
- Changing updates or how a release is published: [docs/adr/0014-updates.md](docs/adr/0014-updates.md)
- Changing the first launch or the setup window: [docs/adr/0013-setup.md](docs/adr/0013-setup.md)
- Changing the grid or the switch between layouts: [docs/adr/0009-grid.md](docs/adr/0009-grid.md)
- Changing Box Flow or the 3D boxes: [docs/adr/0016-box-flow.md](docs/adr/0016-box-flow.md)
- Writing interface text, a commit, or the README: [docs/adr/0006-language.md](docs/adr/0006-language.md)
- Naming a game, system, boot file, or the inspector: [GLOSSARY.md](GLOSSARY.md)

## Build

Compile with `xcodebuild` outside the sandbox. A sandboxed build breaks the `@Observable` macro. `Scripts/verify.swift` checks the library shape on this machine. Starting a game is outside that check. `Scripts/emulators.py` compares the emulator versions in the README with the latest ones upstream; a weekly GitHub workflow runs it and opens an issue for each newer one.
