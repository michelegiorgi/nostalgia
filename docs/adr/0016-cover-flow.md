# Cover Flow

Cover Flow is the third layout: the library as a row of 3D boxes, the selected game facing forward in the middle and the others turned to its sides. It is the last segment of the layout switch, `cube`. As the grid, it hides the inspector and takes the whole window; see [0009](0009-grid.md). Nothing scrolls under the title bar, so the frosted edge never shows. The game's name and, centered below it, its year are under the box in the middle, partway down its reflection and not against the box. The system is left out: the box tells it.

Each game stands in the packaging its system was sold in, built from simple shapes in code, with no model files:

- **Cardboard box**: Nintendo 64, SNES, and NES. The sides continue the colors of the cover's edges. Arcade games had no box, so they get the one of the NES.
- **Disc case with a clear lid**, a flat strip of plastic along the hinge, and a booklet set below the rim: PlayStation and Dreamcast, in the thicker European case, black and blue.
- **Plastic case with a paper sleeve**: PlayStation 2 and GameCube in black, Wii in white, and the deeper Mega Drive and Master System cases.
- **Saturn** came in a tall case or, in Japan, in a square one, so the cover's shape decides.

A cover is never cropped or stretched: the box takes its shape. The boxes keep their real proportions, but small ones are brought halfway to the size of the tall cases, so a disc case is not lost beside one. The sources have fronts only: the spine is printed with the title, smaller when it is long and cut only past that, and the system, and the back with the game's details over the cover out of focus. No console logo is drawn beyond what the cover has, so the strip of a PlayStation or Dreamcast case is left plain. Ribs on it were removed: those cases have none.

A click on a box at the side brings it to the middle, and a double click or Return starts the one in the middle. The left and right arrows move by one game; up and down do nothing. Scrolling moves the row and rests on the nearest game, selecting each one that reaches the middle. Dragging the box in the middle turns it around, to see its spine and back, and it returns to the front when let go. With Reduce Motion on, a selected game is in the middle at once.

The scene is SceneKit. Apple no longer develops it and points to RealityKit, but it draws over the window's own background and its pictures can be made without a window, to check a box. The reflection is a second, upside-down box, since `SCNFloor` needs a floor with a color of its own. Its material replaces what is behind it, alpha included, so a case's parts don't show through one another. A physically based material stayed opaque whatever its transparency, so the clear lid has its own shader: a faint veil, darker at a slant, with white glints on the bevels. An even gray tint read as gray plastic, not clear. The booklet runs under it, since seeing it through the rim is what makes it clear. As on a real case, the lid's clear edge also shows between the strip and the booklet, as wide and as clear as on the other sides. The clear plastic is one shell around the case, so the front and a spine share the rim on the edge where they meet; as separate frames they showed two side by side. The shell is only a beveled rim on every edge: a pane over the cover, however faint, grayed its blacks.

A cover facing forward has the colors of its image. The lights alone brightened it, black to 31 of 255 and middle gray from 128 to 144, so the prints take that back; the figures were measured with gray covers and hold only for these lights.

Only the boxes near the middle are kept, built off the main thread and uploaded to the graphics card before they join the row. The boxes are moved on SceneKit's rendering thread: moved from the main thread, each step waited for the display, and one frame in twenty took 42 ms instead of 18. Frames are drawn only while something moves, and for a few more once it rests.
