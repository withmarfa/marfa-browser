# AGENTS.md for BrowserShell

The browser window's lists and the gallery. The repository's root `AGENTS.md` still governs; this file adds how lists
behave, so a change to them keeps these rules.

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
