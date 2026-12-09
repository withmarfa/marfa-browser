# AGENTS.md for BrowserShell

The browser window's lists, the gallery and the item panel. The repository's root `AGENTS.md` still governs; this file
adds how lists and the panel's properties behave, so a change to them keeps these rules.

## How a list behaves

- **The list is hand-built and keyed by item.** Rows are keyed by the item, with the index range the listing is asked
  for. A list holds IDs and reads only the rows on screen and a margin around them, through `ItemListing`.
- **A list keeps its place.** `PageView` always draws the place's list sheet first. Beside an item it is folded, and
  while an item fills the page it is hidden but kept, so the scroll position and the filter row survive an item
  opening and closing.
- **Each place has a spot (`ListSpot`).** It is the item at the list's top, or the row an item opened from, with that
  item's index. The model restores it by looking for the item only near that index, never by reading the whole list.
  Returning to the place puts the list back at its spot.
- **A click selects on mouse-down.** `clicks(select:open:)` reads the click count and the modifier keys from its own
  event, so a double-click opens and Shift and Command extend the selection.
- **`ListKeys` answers the keys.** It takes a `ListGrid`: one column for a list, `PartSize.galleryColumns` for the
  gallery. Page Up and Page Down take their size from `ListViewport`.
- **Type-to-select reads only the rows read.** It looks at the rows the viewport asked the listing for, never the whole
  list.
- **Option arrows are unchanged.** The HIG gives Option-Up and Option-Down no meaning in a table, so Option changes no
  arrow.

## VoiceOver

- **`itemElement` makes each row and card one element.** Its default action opens the item, and it also has a Select
  action. The open row's value is "Open".
- **The list's name sits on the rows' container**, so VoiceOver says which list it is in.

## Selection and the bar

- **A selected row stays clear of the selection bar.** After the list is put back, `RowScroll.clearSelected` scrolls a
  selected row drawn partly under the bar clear of it, from the places the selected rows report. Clearing the selection
  from the bar goes through the same room.
- **The filter row's scroll.** When the filter row comes or goes while the list is scrolled down, the list goes back to
  its first row.
- **An open item that is gone leaves the selection.** If the Marfa no longer holds the open item, it is dropped from
  the selection.

## The keyboard after an overlay

- **The palette and Quick Add give the keyboard back.** Each notes what held the keyboard as it opens and returns it as
  it closes, through `ShellModel.overlayClosed()`. They never take the keyboard from a text field or the editor.

## The panel's properties

- **The catalog decides the rows.** The panel lists every field the item's type declares (`TypeEntry.properties`), in the
  catalog's order and under the catalog's labels, with those the type inherits. Empty ones show after Show Empty
  Properties; a new item's page starts with them shown (`NewItemModel.showsEmptyFields`). A thumbnail, the title and the
  text are not listed, nor a file's location and the facts the file already shows.
- **A type the catalog does not list** is read whole (`ItemDetail.everyProperty`) and shows what the item holds, each
  value under its field name and read only (`ItemProperties.stored`).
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
- **Move to Bin saves first** (`savedBeforeBinning`: `flushAll(reportShown: false)`, since the notice names only the
  reason), because the Bin refuses a save after that. When a field cannot keep its text, nothing is binned and the
  window stays open. Otherwise the window closes and a browser window shows the notice and Undo
  (`NavigationHub.noticeRequest`).
- **An item in the Bin shows its text to read, with no editor** (`BinnedItemText`, `BinnedTextView`): the text
  of the copy byte for byte, or a line saying the copy does not hold the item. Only an item the copy holds opens in a
  window of its own (`canOpenInWindow`); one only the Bin lists opens in the browser window.
- **Delete for good works from an item window** (`requestPurge`), asks as the Bin does, takes one delete at a time
  (`isDeleting`), and closes the window when the item is gone.
