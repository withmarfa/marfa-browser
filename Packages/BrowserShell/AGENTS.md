# AGENTS.md for BrowserShell

The browser window's lists, the gallery and the item panel. The repository's root `AGENTS.md` still governs; this file
adds how lists and the panel's properties behave, so a change to them keeps these rules.

## How a list behaves

- **`PageModel` holds what a window shows of its place.** Each window's `ShellModel` has its own (`page`), beside the
  `MarfaModel` and never inside it: the listing and how it is narrowed, laid out and selected, the viewport and the
  spots, the open item's watcher, and the lists of Home and of a collection. It reads the window only through
  `PageModel.Window` (whether the place is hidden, and the notices), and `sync()` gives back what changed, so the window
  closes what belonged to the old place.
- **A title counts `listing.total`, not `count`, and shows no number for `nil`.** A list has none while its copy fills
  or before its last page is read; the Bin asks the Marfa for its count, and a failed count gives none.
- **The list is hand-built and keyed by item.** Rows are keyed by the item, with the index range the listing is asked
  for. A list holds IDs and reads only the rows on screen and a margin around them, through `ItemListing`.
- **A list keeps its place.** `PageView` always draws the place's list sheet first. Beside an item it is folded, and
  while an item fills the page it is hidden but kept, so the scroll position and the filter row survive an item
  opening and closing. Folding changes the height above the rows, so the selected row is scrolled back to where it
  was on screen (`keepsSelectedRowAsListFolds`); a list at its top stays at its top.
- **A place's top is the top of its page.** A place entered first, or left at its first row, goes to `ListTop`, above
  its header, not to its first row, which would hide the header.
- **Each place has a spot (`ListSpot`).** It is the item at the list's top, or the row an item opened from, with that
  item's index. `PageModel` restores it by looking for the item only near that index, never by reading the whole list.
  Returning to the place puts the list back at its spot.
- **`ListKeys` answers the keys.** It takes a `ListGrid`: one column for a list, `PartSize.galleryColumns` for the
  gallery. Page Up and Page Down take their size from `ListViewport`. `ListKeys.act` is the one path for a key, from
  the list or from Quick Look, and has the list bring the row moved to into view (`PageModel.reveal`).
- **The gallery's lines are `ListLines`.** Each day starts a line of its own. A line finds a day that starts part
  way along it from the rows it has read, and `PageModel` keeps where, with the item found there, until the query
  changes. Every move, scroll and kept spot in the gallery counts lines through `PageModel.lines(_:)`, never by
  dividing an index by the columns.
- **Add Tag in the menus opens the Add Tag sheet,** for the open item as for a selection. The panel's own picker
  opens only from its Tags row, which can be scrolled out of view or closed.
- **Escape keeps the keys' place.** It clears the selection and nothing else (`clear(keepingPlace:)`), so the next
  arrow moves on from the row the selection was at, not from an end of the list.

## VoiceOver

- **`itemElement` makes each row and card one element,** which opens the item by default and has a Select action.
- **The list's name sits on its page, not on the rows' container,** which is as tall as the list: VoiceOver landing on it
  scrolls the list to its middle.

## Selection and the bar

- **A selected row stays clear of the selection bar.** After the list is put back, `RowScroll.clearSelected` scrolls a
  selected row drawn partly under the bar clear of it, from the places the selected rows report. Clearing the selection
  from the bar goes through the same room.

## Deleting

- **`DeleteFlow` runs every delete.** Each window's `ShellModel` has its own (`deletes`), never the `MarfaModel`. It
  reads what it needs of the window through `DeleteFlow.Window` at the moment it needs it (the Bin's listing, the open
  item, saving before the Bin, the notice). A request holds the window's model (`owner`) until its delete ends, and so
  does a confirmed answer, so what the delete saves, says and closes still reaches the window.
- **A delete never goes to the Bin unsaved.** `unsavedBeforeBinning` is the one step before every request `DeleteFlow`
  sends to the Bin. When the window's model has gone, it gives a reason instead of `nil`, so the delete fails for each
  item it named.
- **One delete at a time.** Every request checks `DeleteFlow.isDeleting` and `isAsking`, and every delete sets its kind
  (`DeleteFlow.deleting`) until the server answers, so a second Delete does nothing.
- **A delete is judged by its own result.** `delete(_:)` gives its `BatchResult`, and a collection's page closes only
  when that has no failures. Never read `notice` to decide what a delete did: anything can post one meanwhile.
- **A delete waits up to 30 seconds for a filling copy** (`ErrorWords.copyUpdating`), on the progress sheet with Cancel
  (`DeleteStep.waitingForCopy`), and ends at once for a copy that is closed or that nothing fills.
- **A quit waits for the running delete.** While `isDeleting` is set, the delete is work registered with `UnsavedText`
  and named by its kind, and its first failure, why it could not start, or that it is still running is the reason the
  quit's alert gives.
- **Cancel stops the running delete** through `stopDelete`, which each delete that Cancel can stop sets as it starts:
  reading a delete's preview, and making a delete through `deleteStoppably(_:)`.

## Sheets and prompts

- **`ShellSheets` presents every sheet and prompt a window shows over its page.** Each window's `ShellModel` has its own
  (`sheets`), never the `MarfaModel`: the info panel, the name, Add Tag and Change Type sheets, a new
  item's page and its leave question, and the Add Files dialog. It reads the window only through
  `ShellSheets.Window` (the targets, the open item, the palette, the notices, a place to go to and what became of an
  action), and holds the window's page only to read what a sheet opens on.
- **A sheet's save never holds the window's model.** It holds the backend and the values it writes, and reaches the
  window through `ShellSheets.Window` only for what the window shows afterwards, so a save that answers after the
  window has gone still writes. A sheet with text is presented through `ShellSheets.dismissing(_:)`, so Escape cancels
  it and keeps nothing.

## Quick Look

- **Quick Look follows the selection.** Each window's `ShellModel` has its own `QuickLook`, which reads the file of
  the item the selection ends at and reads it again each time that item changes, by a key or a click. The system's
  shared panel finds the window's `QuickLookController` after the window in the responder chain; SwiftUI's
  `quickLookPreview(_:)` shows one file and keeps the arrows for itself.
- **The panel's keys are the list's.** An arrow or a page key in the panel goes through `ListKeys.act`. Space and Escape
  close Quick Look and leave the selection.

## The open Marfa's model

- **One `MarfaModel` for each open copy, shared by every window.** `AppRoot` makes it, keyed by the Marfa's instance ID
  and with no singleton, and gives it to every browser window, item window and the panel over another app. Each window
  makes its own `ShellModel(marfa:)` on it, keyed on the model (`.id(ObjectIdentifier(marfa))`) so a new model makes the
  window's models again, and the panel makes a `PaletteHost` and a `QuickAddHost` on it. It holds the catalog, the
  overview (every item) and its counts by type, the favourites and their probes, the held changes, the set-aside
  changes, and the recent items and types. A window never reads these again itself and starts no loop for them.
- **`AppRoot` stops it when the copy closes** (`MarfaModel.stop()`). After it `isFavourite` answers `false` and makes no
  probe, and a window or panel that still holds it draws what it last had.
- **Recent items keep 50 in one store** (`MarfaModel.recent`). The palette shows the first `PaletteHost.recentShown` (20),
  so no path can cut the list: every open records into it, the panel's too.
- **Setting a favourite is quiet.** The page and every row menu use `ShellModel.setFavourite(_:of:)`, and the palette
  `PaletteHost.setFavourite`, which it calls; each says only a failure. A menu fixes its targets before the task starts.

## The catalog

- **A read that fails keeps what the catalog had.** `ItemCatalog.types()`, `views()` and `tags()` throw when the copy
  cannot answer, never an empty list, so `MarfaCatalog` keeps the last types, views and tags it read and draws no empty
  tabs. Where nothing was read yet, it is empty.
- **It follows the copy.** `catalogChanges()` gives `.all` first, then what changed, and `MarfaCatalog` reads the parts
  named after gathering a run of changes for 250 ms. It reads everything again when the link comes back online. A window
  that makes a change reads the part itself only where it needs the answer at once (a saved view it is about to go to).
  Reads can overlap, and a part read after a newer read of it has started is dropped, so the older answer never wins.

## The palette and Quick Add

- **`PaletteHost` and `QuickAddHost` are the palette's items mode and Quick Add, for a browser window and for the panel
  over another app alike.** Each window's `ShellModel` has its own pair (`paletteHost`, `quickAddHost`), and the panel
  (`AnywherePanel`) has a pair of its own, never a `ShellModel`. They read the open Marfa from the `MarfaModel` and the
  window only through `PaletteHost.Window` and `QuickAddHost.Window`, whose closures the panel gives itself.
- **What the window adds stays in `ShellModel`.** The commands mode, the places and the favourites (`commandSections`,
  `run(_:)`) reach the host through `PaletteHost.Window`, so the panel's palette has none: its mode button hands the
  commands to a browser window (`searchCommands`), its Actions offer no Move to Bin (no `moveToBin`), and Quick Add offers
  no Add Text (no `addText`).
- **Only one of them shows.** Quick Add holding words stays and the palette does not open; an empty Quick Add gives way.
  Quick Add opening closes the palette at once.
- **The Return that finds nothing keeps the words.** In both, `PaletteHost.makeItem` registers the words as typed with
  `UnsavedText` until the item exists, and a failed make reports them. Quick Add's text rules, Tab and Shift-Tab
  inside it and its Esc are the `QuickAddModel`'s, so they hold in the panel too.

## The keyboard after an overlay

- **The palette and Quick Add give the keyboard back.** Each notes what held the keyboard as it opens and returns it as
  it closes, through `ShellModel.overlayClosed()` in a browser window, and in the panel `FloatingPanel` returns it to the
  app the person was in. They never take the keyboard from a text field or the editor.

## The panel's properties

- **The catalog decides the rows.** The panel lists every field the item's type declares (`TypeEntry.properties`), in the
  catalog's order and under the catalog's labels, with those the type inherits. Empty ones show after Show Empty
  Properties; a new item's page starts with them shown (`NewItemModel.showsEmptyFields`).
- **A change goes through `PropertyEditModel`.** A control left as it started writes nothing, so a value is only ever
  written as typed. Free text edits in a multi-line field that keeps its line breaks. A value that holds a CR or a CRLF
  is only shown (`Row.isReadOnly`), because a text field gives a CR back as an LF and would rewrite the bytes. A list
  of entries, an object, a kind the app does not know and a file's `mime_type` are only shown.
- **A list of entries has a row for each entry.** Its members are joined in the order the catalog lists them
  (`TypeProperty.entryMembers`), and its label follows as a quiet note. An email or a web address is a link only where
  it is one address (`PropertyLink`).

## An item's own window

- **Its commands act on its item alone** (`ShellModel.windowItem`), whatever a browser window shows. What the item's
  state allows is `ShellModel.allows(_:for:)`, shared with the page's More menu: an item in the Bin is offered Restore
  and Delete, and nothing that changes it.
- **Commands for places and making are handed over.** `handOverFromItemWindow` puts them in the shared
  `NavigationHub` (`commandRequest`) and brings a browser window forward. The window with the keyboard takes the
  request (`takesHandedRequests`), and it waits in the hub until one has.
- **An item's own window never moves the shared navigation.** Beside the list or in the full pane, a related item
  opens in a browser window and brings it forward. In its own window it opens a window of its own. Related items follow
  the Open Items setting (`openFromItemWindow`).
- **Move to Bin saves first** (`unsavedBeforeBinning`: `flushAll(reportShown: false)`, since the notice names only the
  reason), because the Bin refuses a save after that. When a field cannot keep its text, nothing is binned and the
  window stays open, and a delete gives a failure for each item it named. Otherwise the window closes and a browser
  window shows the notice and Undo (`NavigationHub.noticeRequest`).
- **An item in the Bin shows its text to read, with no editor** (`BinnedItemText`, `BinnedTextView`): the text
  of the copy byte for byte, or a line saying the copy does not hold the item. Only an item the copy holds opens in a
  window of its own (`canOpenInWindow`); one only the Bin lists opens in the browser window.
- **Delete for good works from an item window** (`DeleteFlow.requestPurge`), asks as the Bin does, takes one delete at
  a time (`DeleteFlow.isDeleting`), and closes the window when the item is gone.

## A file's page

- **A file item never shows the editor.** Its page is a viewer for what the file is (picture, PDF, saved web page,
  audio, video), or its text read only (`TextFileViewer`: UTF-8 text of at most 1 MB, in a selectable monospaced view),
  or its name, type and size with Quick Look and Open With… (`FileInfoPage`). A text file over the cap, or one that is
  not UTF-8, shows the information page. A file that is not held or cannot be read shows the problem page.
- **The editor is for every other item.** `ItemFileHost.content` decides it from the item's kind and the file's state.
- **Open With, Save a Copy and Print act on the file the page shows** (`ItemFileCommands`, told by `ItemFileHost`), and
  are dimmed until it shows, so none waits for a file not on this Mac. Each takes its own `fileCopy`, so another app
  never edits the page's or the Marfa's copy. No Show in Finder: the copy keeps bytes under their hash, not a file.

## Undo

- **The model keeps its own undo manager for item steps** (`ShellModel.undoManager`), never the window's, which typing
  uses. Archive, Unarchive, Move to Bin and Restore register a step (`ShellModel.remember`) on it. The notice's Undo
  and Command-Z run the same step once: whichever runs first spends it (`UndoTarget.isSpent`). A step that fails for
  some items is told, and only the items that failed are offered again.
- **Edit > Undo and Redo are ours** (`CommandGroup(replacing: .undoRedo)` in `ShellCommands`), decided by `UndoRouting`.
  While text holds the keyboard they forward `undo:` and `redo:` down the responder chain; otherwise they act on the
  model's manager. Text is an editable `NSTextView` or a view in a `TypingSurface` (`BrowserCore`), which the item
  editor's web view is; a viewer's web view is not.
- **Not undoable here:** tier moves, Change Type, tags and Delete for good. A tier move needs each item's earlier tier,
  which the model does not hold for items it never read, and a type change can drop fields.
- **The panel over another app has no undo manager.** It shows no notice, and its palette offers no action that can be
  undone.

## The menu bar

- **The menu bar's File, Edit > Find, View and Go items follow Settings > Appearance > Menu style.** `Commands` have
  no window to read the environment from, so the app gives `ShellCommands` the choice (`menuIcons`), and an item shows
  its symbol only under With Icons. The commands are listed in `fileSections`, `editSections`, `viewSections` and
  `goSections`, and each has a symbol, so a menu's items all show one or none do.
- **With no browser window, the menus still work.** While no browser window has the keyboard (every one closed, or Settings
  or the setup window in front), New Item, Quick Add, Search Items, Search Commands and the Go places stay enabled
  (`NoWindowCommands`). Choosing one hands the command to the shared `NavigationHub` and brings a browser window forward,
  opened first when none is open (the app's `ShownWindow.bringForward`), and the window that opens takes the request as an
  item's own window's request is taken. A command that acts on an item stays dimmed. The Window menu's item named for the
  app (Command-0) shows the browser window the same way. With no Marfa open, the commands stay dimmed.
- **Each command is under the menu that lists it.** A command's `menu` is the menu whose `fileSections`, `editSections`,
  `viewSections` or `goSections` hold it, because the Shortcuts pane groups by it. A command no menu item or palette row
  can run is not in the catalog.
- **Find, Find Next and Find Previous act on the page that shows** (`editSections`): a page that can find, the note or
  a PDF (`PDFFind`), registers with its window's `FindTarget` as it appears; elsewhere they are dimmed. SwiftUI adds no
  system Find submenu to the Edit menu.
