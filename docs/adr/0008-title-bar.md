# Title bar

The title bar carries the controls, and the list starts right under it. There is no filter row inside the window.

Search and the system filter sit at the trailing end of the main column, right before the inspector. The switch between list and grid comes right before search; see [0009](0009-grid.md). Play and Settings belong to the inspector's toolbar and stay on its trailing edge. Both are icons, with their name as the tooltip. Play is `play.fill` until the emulator from the last launch is still running; the same button is then `stop.fill`, tooltip Stop, and quits that emulator. Settings is `gearshape`. A `chevron.down` sits between them and opens the display menu: Window, then Full Screen Monitor 1, 2, and the rest of the connected monitors, each with the display's name. The check stays on the last choice. The chevron is its own toolbar item, so the blank inset is still measured from Play. A blank toolbar item between the two groups is as wide as the inspector, minus the room Play and Settings take. Its width is measured from the window, so it follows the inspector when the column is resized. Leaving that item out pushes search and the filter over the inspector. Placing all four controls in one group moved Play and Settings out of the inspector, and that was rejected.

The system filter sits inside the search field, on its trailing side, with no border or background of its own. The field keeps the system rounded bezel and placeholder. Its text starts a few points in from the leading edge and stops before the menu.

- The field is an AppKit `NSTextField` whose cell narrows the text rect. Swapping the cell under SwiftUI's `TextField` at runtime drew a second, borderless field on top of the real one, and that was reverted. The text rect is narrowed once; the field editor already uses it, so narrowing the edit frame too halves the room while typing.
- The field's focus is a binding that follows the field editor. Leaving the field with Tab or a click sets it back to false, so Command-F can focus it again.
- The filter is a `Menu` with its own label, the system name and an up-down chevron at 12 pt, wrapping an inline `Picker`. In the toolbar, SwiftUI draws a menu `Picker` itself and ignores `.font`; there is no `NSPopUpButton` to adjust.

The list header has no separator on the leading edge of the Game column. SwiftUI's header cell draws one there, against the table's inset. The cell keeps its SwiftUI class, and the first two points of each draw are clipped. Every column header still sorts.
