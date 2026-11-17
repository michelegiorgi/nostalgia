# List focus

On launch the search field was becoming first responder. A click on a row then left the keyboard there, so the selection did not follow the click and the arrow keys edited the search text.

When the library opens or a scan finishes and nothing is selected, select the first displayed game and move key focus to the table. The last game selected on its own is kept in the app's defaults and selected again at the next launch, if it is still in the library; the list then opens with it in the middle, and the grid opens already scrolled to it. A click inside the table makes the table first responder and clears search focus, so that same click selects the row. Up and down then move the selection through the displayed rows and scroll the chosen row into view.

Return launches the selected game, unless an emulator started from here is still running. Command-F, or a click in the search field, gives that field the keyboard; while its field editor is active, Return and the arrows stay in the text. When the field editor ends, the search focus goes back to false, so the next Command-F focuses the field again.
