# Setup

The first launch opens a setup window in place of the main one, which would be empty. A first launch is one with no saved settings, so a Mac that already runs Nostalgia never sees it, unless Reset Nostalgia… in Settings deletes them and opens setup again; see [0012](0012-settings.md). Nothing is saved or scanned until setup ends: quitting or closing the window in the middle shows it again from the start next time.

The window is 720 by 680 points with no title bar, and every step sits in the middle of the room above the buttons, both ways. A step taller than that scrolls. The buttons sit side by side in the middle of the bottom edge: Back from the second step on, with `arrow.left` and ⌘[, and Continue, with `arrow.right` and Return, called Start Playing on the last step. Each is a round button 44 points wide with no label beside it; the name is its tooltip. The first design had only a small round arrow under the step, and no way back; labels beside the buttons, with Back and Continue at the two corners, were tried and dropped.

1. The app icon, the name, and one line.
2. The emulators, as checkboxes in two columns with their systems, as in General. Those found in their usual place (`Emulator.defaultLocations`) are already selected.
3. One step per selected emulator, in the order of Settings: its application or program with Choose…, and its systems' folders with Add Folder… and a remove button on each. Both are filled in as [0003](0003-library-import.md) reads them. Each is a box with its title above, as a group in a grouped form, 60% of the window wide and centered; inside it, text and buttons are aligned to the leading edge as usual. Everything centered, path over button, read badly with long paths.
4. Choose an Appearance, the three choices of General. A choice shows on the window at once and is kept only when setup ends, as the rest is.
5. Setup Complete, and the arrow opens the main window.

Skip, at the top right, ends setup at any step. Ending it, by Skip or at the last step, turns on only the emulators whose step was passed with Continue and are still checked, and keeps only their folders. Going back keeps what was changed in the steps. The others are off, as from Settings, so Skip on the first step opens an empty library. Then the library is synced, which on an empty library is a rebuild.

## Which window opens

SwiftUI keeps a closed window's state for the next time it opens in the same run, so setup opened again by Reset Nostalgia… showed the step reached the time before. The setup view takes a new identity on each reset, which starts it from the welcome with the applications and folders found again. The main window opened after that setup is the same window with the same views, so what the main window places once it is in a window, the toolbar inset and the hidden title bar background over the inspector, is placed again each time the window is shown; without it the main column's title bar background covered the top of the inspector.

The main scene's launch behavior is suppressed while setup is due, and the setup scene's is presented; `defaultLaunchBehavior` needs macOS 15. A main window left open by an earlier run still comes back at launch, so the main window hands over to the setup window when it appears while setup is due. Both windows quit Nostalgia when closed, and the setup window only while setup is not over, which is asked as it closes: a view update arrives after the window is gone.

The setup window was checked with a second bundle identifier and `CFFIXED_USER_HOME` set to an empty folder, which gives a first launch without touching the real settings or library. The home override alone is not enough, since the defaults still come from the real domain.
