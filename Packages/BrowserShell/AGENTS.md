# BrowserShell

The browser window, its lists, commands and item windows, and the panel (`Anywhere/`) over another app. The root
`AGENTS.md` still governs. For text fields, sheets and quitting, read `Packages/BrowserCore/AGENTS.md` too.

## Who owns what

- **One `MarfaModel` serves every window of an open Marfa,** keyed by instance ID and made by `AppRoot`. It holds what
  they share: the catalog, the counts, favorites, held and set-aside changes, and recent items. A window never reads
  these again itself and starts no loop for them.
- **Each window has its own `ShellModel`,** which owns its `PageModel`, `DeleteFlow`, `ShellSheets`, `QuickLook`,
  `PaletteHost` and `QuickAddHost`. Never put one of these in the `MarfaModel`.
- **Each of these reads its window only through its own `Window` type,** at the moment it needs it, so it also works
  where there is no window. The panel over another app has its own `PaletteHost` and `QuickAddHost`, and no
  `ShellModel`.
- **The panel offers nothing that needs a window:** no commands mode, no Move to Bin, no Add Text, no notice and no
  undo.

## Lists

- **A title counts `listing.total`, not `count`, and shows no number for `nil`,** as while the copy fills.
- **A long list shows its first rows before it lists the rest.** What needs every item, or the last one, waits while
  `listing.isListingMore`, and does nothing but say so when the rest cannot be read (`saysWholeListIsUnread`).
- **Rows are keyed by the item,** and a list reads only the rows on screen and a margin around them.
- **The Bin's Expires column shows the date the Marfa gives (`BinDates`),** read a page of rows at a time, and works one
  out only where it gave none. The dates last one visit and one retention setting, and an item binned again is asked for
  again by its deleted date, because its version does not change.
- **`PageView` always keeps the place's list in the view tree,** folded or hidden while an item shows, so its scroll
  position and filter row survive.
- **A place's top is `ListTop`, above its header,** not its first row, which would hide the header.
- **Returning to a place looks for its spot (`ListSpot`) only near the saved index,** never by reading the list.
- **`ListKeys.act` is the one path for a key,** from the list or from Quick Look.
- **Count the gallery's lines through `PageModel.lines(_:)`,** never as an index divided by the columns, because each
  day starts a line.
- **Escape clears only the selection** (`clear(keepingPlace:)`), so the next arrow moves on from the row it was at.
- **A selected row stays clear of the selection bar** (`RowScroll.clearSelected`).
- **A collection opens as its page, except one in the Bin.**
- **Add Tag in the menus opens the Add Tag sheet,** for the open item too, because the panel's Tags row can be out of
  view.
- **Put the list's accessibility name on its page, not on the rows' container.** The container is as tall as the list,
  so VoiceOver landing on it scrolls the list to its middle.

## The catalog

- **A read that fails throws; it never gives an empty list.** `MarfaCatalog` then keeps what it last read, so a failure
  never empties a window's tabs.
- **Reads can overlap.** A part read after a newer read of it has started is dropped, so the older answer never wins.

## Deleting

- **`DeleteFlow` runs every delete, one at a time.** Every request checks `isDeleting` and `isAsking`.
- **Nothing goes to the Bin unsaved,** because the Bin refuses a save after that. `unsavedBeforeBinning` runs before
  every request to the Bin, and when a field cannot keep its text, or the window's model has gone, the delete fails for
  each item it named.
- **A request holds the window's model until its delete ends,** so what the delete saves, says and closes still reaches
  the window.
- **Judge a delete by its own `BatchResult`,** never by reading `notice`: anything can post one meanwhile.
- **A delete waits up to 30 seconds for a filling copy,** and ends at once for a copy that is closed or that nothing
  fills.
- **A running delete is work registered with `UnsavedText`,** so a quit waits for it. A delete that Cancel can stop sets
  `stopDelete` as it starts.

## Sheets, Quick Look and the keyboard

- **`ShellSheets` presents every sheet and prompt over a page,** each with text through `dismissing(_:)`.
- **Quick Look uses the system's shared panel with our own controller,** because SwiftUI's `quickLookPreview(_:)` shows
  one file and keeps the arrow keys for itself.
- **The palette and Quick Add give the keyboard back** to what held it as they opened, and never take it from a text
  field or the editor meanwhile. In the panel, `FloatingPanel` returns it to the app the person was in.
- **Only one of the palette and Quick Add shows.** A Quick Add that holds words stays, and the palette does not open.

## An item's properties

- **The catalog decides the rows:** every field the type declares or inherits, in the catalog's order and under its
  labels.
- **A change goes through `PropertyEditModel`.** A control left as it started writes nothing.
- **A value that holds a CR or a CRLF is only shown** (`Row.isReadOnly`), because a text field gives a CR back as an LF
  and would rewrite the bytes. A list of entries, an object, a kind the app does not know and a file's `mime_type` are
  also only shown.

## An item's own window

- **Its commands act on its item alone** (`ShellModel.windowItem`), whatever a browser window shows.
- **It never moves the shared navigation.** Commands for places and for making items go to a browser window through
  `NavigationHub`, where a request waits until a window has the keyboard. With no browser window open, the menu bar uses
  the same path.
- **What an item's state allows is `ShellModel.allows(_:for:)`,** shared with the page's More menu. An item in the Bin
  is offered Restore and Delete, and nothing that changes it.
- **An item in the Bin shows its text to read, byte for byte, with no editor.** Only an item the copy holds opens in a
  window of its own; one that only the Bin lists opens in the browser window.

## A file's page

- **A file item, a conversation and a table never show the editor** (`ItemFileHost.content`).
- **Open With, Save a Copy and Print each take their own `fileCopy`,** so another app never edits the page's or the
  Marfa's copy. They are dimmed until the page shows its file.
- **There is no Show in Finder on purpose:** the copy keeps bytes under their hash, not as a file.

## Undo

- **Item steps use the model's own undo manager** (`ShellModel.undoManager`), never the window's, which typing uses.
- **The notice's Undo and Command-Z run the same step once** (`UndoTarget.isSpent`). When a step fails for some items,
  only those are offered again, and a notice that says some failed still offers Undo for the items that did move.
- **An item already as the action asks is left out of its count, its Undo and its Redo.** The backend names it in
  `BatchResult.unchanged`, `ShellModel.report` and `perform` count and undo only the rest, and the selection still lets
  go of it. A previewed Move to Bin names it too, when the Bin already holds it by the time the delete comes to it. A
  notice for a selection with none left to move offers no Undo and adds nothing to Command-Z.
- **Edit > Undo and Redo are ours** (`UndoRouting`). They go to the text while an editable `NSTextView` or a view in a
  `TypingSurface` holds the keyboard, and to the model's manager otherwise. A viewer's web view is not text.
- **Tier moves, Change Type, tags and Delete for good are not undoable on purpose.** The model does not hold the earlier
  tier of an item it never read, and a type change can drop fields.

## The menu bar

- **`Commands` have no window to read the environment from,** so the app passes `ShellCommands` the menu icon choice.
  Give every command a symbol, so a menu's items all show one or none do.
- **A command's `menu` is the menu whose sections list it,** because the Shortcuts pane groups by it. A command that no
  menu item or palette row can run is not in the catalog.
- **SwiftUI adds no system Find submenu,** so Find, Find Next and Find Previous are ours and act on the page registered
  with the window's `FindTarget`.
