# ItemEditor

The editor for an item's title and text: the session that saves it, the web view host, the formatting bar, and the page
(`Page/`) with its built file in `Sources/ItemEditor/Editor/`. The root `AGENTS.md` still governs. Read this file before
you change the editor, and `Packages/BrowserCore/AGENTS.md` for the rules every text field shares (`UnsavedText`, a
window closing, a quit).

`ItemEditor` reads and saves one item only through `ItemDocument`, and registers its title field and its body each with
`UnsavedText`. These rules keep a person's text.

## Holding and saving text

- **Text is held byte for byte.** An item opened and left alone is never saved, and two texts that differ only in how a
  character is composed are different texts.
- **A save sends each changed part on the version it was read at,** or on a later version an update shows the part
  unchanged at. Two parts go in one edit only when they are on one version. Every `SaveOutcome` has a visible result:
  held or refused text stays in the editor and in a file (`TextRescue`), where the person can copy it or try again.
- **Every state change of `EditorSession` runs as one job on its serial queue** (`serially`). Typing never waits, and a
  job never awaits another job, which deadlocks (`serially` asserts so). The jobs keep each part's saves in a
  `PartLedger` and what the person was told and answered in a `TellingLedger`.
- **A change made elsewhere to the open item never replaces unsaved typing,** and one item open in two windows saves
  through the Marfa's own merge, never over the other window's text.
- **A link is read by the core where it stands** (`AuthoredLink.contexts(of:in:)`), because `\|` in a table cell is the
  table's bar. Reading where the links stand runs off the main actor, because a long body takes long enough to stall the
  window.
- **Each report from the page, and the text it hands over when asked, carries the number of the showing it was typed
  into.** The session remembers the version each recent showing was based on. Text from a showing the page has since
  replaced is saved on that showing's version, so the Marfa merges it or keeps it as a copy and never writes it over
  the newer text.
- **The page reports a change to the body, never the whole body, as typing goes** (`spliced`): what it replaced since
  its last report of the showing, in UTF-16 code units, with the report's number and the new length. The app applies
  it to its copy of that showing (`PageText`). A report out of turn, or one that does not fit the copy, never guesses:
  the app takes no report of that showing until the page sends its whole text (`resendText`). A flush hands the whole
  text over whenever the app does not hold the page's last report.
- **`SaveOutcome.saved(version:)` is the version the write itself made.** The editor raises the version it bases its
  next save on only to that one, and takes up a later change it heard of meanwhile from `ItemDocument.updates()`. When
  the answer carries no version, the data layer gives the version the save was based on; the editor then reads the item,
  and takes the version the copy holds when the copy holds exactly the saved text, so its next save is not taken for a
  conflict. A settlement for text other than the part's queued text answers older text, so it only raises the version.
  Version never decides it, because an answer with no version gives the base version.
- **`SaveOutcome.merged(version:fields:)`** means the Marfa settled a collision on a field the save sent by the type's
  merge policy, under which the item keeps the text the save sent, at a version that can be more than one past the
  version the save read. The editor treats it as `.saved` and does not read the answer's fields, which are the item
  type's names.
- **A save the data layer has not heard back on within its patience is `.queued`,** online too, and its answer comes as
  a `SaveSettlement`. Queued text counts as kept, and its answer is kept until the editor has it or closes. An answer
  that comes after the item's editor closed reaches no editor: a refusal then is left in the working copy's queue, and
  the status popover lists it (`ChangeReading`).
- **Text typed while an earlier save of it waits in the queue goes to the queue too,** on the version both were read
  at: the core moves it onto the version the earlier save makes. It never waits only in memory. Each field goes in an
  edit of its own then, because the core moves an edit onto a copy the earlier save becomes only when the edit changes
  nothing but the fields the copy keeps.
- **After a save is kept as a copy, text typed since in each part that went to the copy goes to a file,** never to the
  item on the version the copy was made from, until the person opens the copy or shows the item's text. The answer says
  which parts went to the copy (`SaveOutcome.keptAsCopy`'s `copied`); the others are saved at the answer's version, with
  no read, because the working copy can show sent text it does not hold. When the answer does not say, every part is
  held. A save queued before the copy follows it to the copy; when it lands on the item instead, the item holds that
  text, so saving goes on to the item and the notice says so.

## Where the item stands

- **The editor learns from a document that reports where its item stands** (`DocumentPresenceReporting`) when the item
  has not reached this Mac yet, so a read that fails then shows "Not on This Mac Yet", and when it is moved to the Bin
  or deleted while open.
- **An item in the Bin has nothing to edit,** so the item page shows no editor for an item opened there
  (`ItemPageView.showsEditor`). An item moved to the Bin while its editor is open keeps that editor, which sends
  nothing, keeps what is typed in a file and says it saves on restore; then it does, and the file and notice go.
- **An item deleted elsewhere replaces the editor** with the page's empty state, which names the file that holds any
  text the editor could not save (`ItemPageView.goneDetail`). A purge does the same.

## Text not kept

- **`EditorSession.unkeptText` is the one list of text the Marfa does not hold.** Each piece has its text, why it is not
  kept (`reason`, which never says where the text is) and the file that holds it byte for byte as it is
  now, if one does. The close dialog, every flush and the report after a close read this list.
- **A piece is acknowledged only when the person answers something that named it and its file:** Quit Anyway
  (`UnsavedText.wentAhead()`, which reaches `EditorSession.quitConfirmed()`, for the pieces the quit's flush named), OK
  or Show in Finder on a report, or Dismiss on the notice that names it. A notice that only shows acknowledges nothing,
  and neither does Close in the close dialog, which names no file. Text that changes, or goes to a new file, after it
  was acknowledged needs a new answer, and text in no file is never acknowledged.
- **`hasTextNotKept` is true while some piece is not acknowledged.** While the editor shows, a flush the person sees
  fails for every piece not acknowledged, naming the item, the field, the reason and the file, so after Don't Quit the
  next quit asks again. A flush whose caller says it shows the report (`reportShown`, which Allow More sets false)
  counts as having told the person, so a session that stops afterwards does not report the same text again, but it is
  not an acknowledgement.
- **Every text written to a file is a new file of its own.** A newer draft of the same field from the same editor
  replaces that editor's earlier file for the field, and that file is removed once the field's text is saved, if it
  still holds, byte for byte, what the app wrote. One the person changed, or one the app cannot read, stays where it
  is, and once its text is saved a notice that named it still does. Otherwise a notice names the file that holds its
  text now, never one that was removed.

## Leaving an item and closing a window

- **Leaving an item locks the editor first, then saves again until nothing typed meanwhile is unsent,** then reports at
  once what it could not save, as a window close does. The pane going calls `EditorSlot.clear()`, which closes the
  editor. Each item's page makes its own editor (`.id(itemID)` in `ItemPageView`), so leaving an item is its pane going.
- **Flushing one field never cancels the other's pending save.** A page that cannot hand its text over is asked once,
  and the body the session already holds is still saved. A page that has not taken in the text yet, such as one still
  loading for the first time, has shown nothing to type in, so it is not asked, and a close then waits for no page.
  The page has taken in the text once its `load` call answers, or fails in the page; a page that loads again after its
  process ended is still asked.
- **A field whose text the person has neither acknowledged nor been told of stays registered with `UnsavedText` after
  its editor goes,** until a flush whose report the person sees names it. So does text that leaving puts in a file,
  such as text held for a copy or a late report the Marfa refuses, since the notice that names the file closes with the
  editor.
- **A stopped session sends nothing.** It no longer hears of newer versions, so a save from it could write over text
  saved since. A pane that goes before its editor is made makes none.
- **Every window close goes ahead and never waits for a save.** The editor saves as it does when leaving an item
  (`EditorModel.close()`), and the save finishes after the window has gone. Text that cannot be saved goes to a file,
  and the person is told at once: `EditorSession.reportAfterClosing()` flushes the fields it left registered as a
  report the person sees, and `UnkeptTextReports` shows it in the window active last (a browser window or an item
  window), or in an alert of its own when no window is open. The alert names the item, the field, why and the file, and
  offers Show in Finder. It never says the text is still in the editor, since the editor has gone. A report moves to
  another window, or to an alert of its own, when the window that shows it closes, so it is never lost.
- **A report counts as read only when the person dismisses it with one of its buttons,** or chooses Quit Anyway in a
  quit's alert that listed it: that window may be minimized, on another Space or hidden. Until then it is registered
  with `UnsavedText`, and a quit, a sign-out or closing the Marfa asks and lists it. Once it is read, the next quit does
  not ask again; text that could not go to a file never counts as kept.
- **A window whose editor holds text not acknowledged asks before it closes,** with SwiftUI's
  `dismissalConfirmationDialog` (`EditorPane`). Its message (`EditorSession.closeMessage`) names no file, since SwiftUI
  does not redraw a dialog's message while it shows, and a file can be written meanwhile. So Close acknowledges
  nothing: the window closes, and the report after it names each file. Cancel keeps the window open. `shouldPresent` is
  a plain `Bool` from the view's last render; when it is stale, such as text refused after that render, the close goes
  ahead and the report after the close tells the person. It asks nothing while `UnsavedText.quitting` is set, since the
  quit's alert asks instead.

## The title

- **The title is typed in the page.** The page draws the item's heading (the title's field, the line under it and a
  bookmark's link) above the text in its one scroll container. The shell gives the line and the link as words
  (`ItemHeadingLines`), and the app sends the heading's sizes and colors from the design tokens (`EditorHeading`), so
  the page copies none by hand. `EditorSession` still holds the title and registers it with `UnsavedText`; the page
  only tells it of each change, at once (`titleChanged`).
- **The page keeps the title byte for byte.** A `<textarea>` gives a CR and a CRLF back as an LF, so the page takes
  only what the person changed from the field and keeps the rest of the title as the item holds it (`applyEdit`), and
  it says nothing of a title nobody changed. Text an input method is composing is not the title until it is committed.
- **The session never sets the page's title over a change on its way.** A flush asks the page for the title first
  (`handOverTitle`), and a title changed elsewhere is offered (`offerTitle(_:replacing:)`), which the page takes only
  while its field holds the title the session has or the offered one, or nothing typed since the session last showed a
  title there. An offer the page does not answer in time is made again, and a page that has never shown a title is
  asked for none. Only the first showing and Show the Item's Text set the title outright.
- **The title shows where the keyboard is** with its caret and no ring: InkKit's ring round the whole text is turned
  off with its own token (`--inkkit-surface-focus-width`), and a control in the text keeps its ring. WebKit's
  substitutions are off for the title as for the text, and InkKit's act only on the text.
- **An item whose type has no title field shows no title and never saves one** (`ItemText.hasTitleField`, `true`
  until the type is known). The page hides the title's field and gives its keyboard to the text. A title typed before
  the editor learned this goes to a file with a notice; a `title` property the item already holds is left as it is.
- **While the page loads, `ItemHeading` stands in for the heading in the same place,** except for an item with no
  title, and `EditorHeadingPlaceTests` holds the two to within a point. The page says when the title has scrolled out
  of view (`titleVisibility`), and the item's bar then shows it. A new item's page gives the item's page the caret its
  title held at Add (`ItemHeadingLines.titleCaret`).

## The page and the Editor settings

The page is TypeScript over `@withmarfa/inkkit`, pinned exactly, in `Page/`. Its built file is committed in
`Sources/ItemEditor/Editor/`, so a build of the app needs no Node. After a change to the page, run
`pnpm install --frozen-lockfile && pnpm test && pnpm build` in `Page/` and commit the built file: CI builds it again
and fails when the committed file differs. `Page/bridge-messages.json` is the one list of what the page and the app
say to each other, and both sides test against it.

- **The panel's outline is the page's own** (`outline`, `PageOutline`): InkKit's headings, which count one in a quote,
  a callout or a list item, a setext heading and an empty one, with their words as InkKit reads them. The page sends
  them as the text loads, then after a pause in changes (`outlinePause`) only when they differ, never per keystroke.
  While the page scrolls it sends, at most every tenth of a second and only on a change, the heading drawn above a line
  a quarter of the way down, or above the bottom of the view at the end of the text (`headingInView`). The app forgets
  both as the page locks or ends, so the panel offers a heading to go to only while the page takes input. A click
  names the heading by its place and its text (`goToHeading`); when an edit the outline has not caught up with has
  moved it, the page goes to the first heading that reads the same. The heading scrolls to the top with the caret at
  its start, and InkKit opens a folded section the caret goes into. It is the heading in view until the page scrolls,
  since one near the end of the text cannot reach the top.
- **The open item follows the Editor settings, live** (`EditorTextSettings`, sent with the page's `setSettings`). The
  fonts, the size and the column's width are InkKit's styling tokens on the page's root, and change only how the text
  is drawn. So does the highlight's color from Appearance, the page's own `--marfa-highlight` on the root, because
  InkKit has no token for it.
- **Smart Quotes and Dashes, and Continue Lists, act only on what the person types as they type it,** never on text
  loaded, pasted or already in the item. Check Spelling sets InkKit's `spellcheck` and WebKit's continuous spell
  checking, which is off for the app until it is turned on.
- **WebKit's own text checking that changes typed words stays off** before each page loads (smart quotes and dashes,
  text replacement, automatic spelling correction), because it follows the Mac's keyboard settings and knows nothing of
  Markdown. `EditorSettingsTests` fails when WebKit stops offering the setters. The choices hold for every web view in
  the app and are saved in the app's defaults.

## Pictures in the text

- **A picture pasted or dropped on the text is a file item attached to the item** (`PictureAttaching`), made as Add
  Files makes one, in the copy first, so it works offline. The picture and its `attached-to` edge are queued first, then
  the page writes the embed, which the body saves as any typing does. Each paste makes a new item.
- **The embed is `![alt](path)`, where the path is the picture's title percent-encoded,** because Marfa resolves an
  embed's name among the item's attachments first, and the copy gives each attachment a title no other attachment of
  the item has.
- **The page shows a picture from `marfa-picture://picture/<reference>`** (`PictureSchemeHandler`), which answers only
  with a picture the copy holds. InkKit's `images` adapter asks the app for each import and export.
- **The editor refuses with why, before it attaches anything,** a file that is not a picture, a paste into a code
  block or the Markdown source, an item whose document takes no pictures, and text not saved to the item (in the Bin,
  deleted, or held for a copy). Marfa limits no picture's size; a paste's limit (`largestPaste`) is the most base64 one
  JavaScript string holds.
- **A picture attached but left out of the text is told of with the embed to paste** (`UnkeptTextReport`), as when
  InkKit ends a paste at a refusal or as the editor leaves. Each import names the paste's earlier pictures
  (`earlier`), and the page names any missing from the text when the paste ends (`picturesNotPlaced`).
- **A drop of files on the text puts pictures in it only while the text takes them** (`EditorWebKitView.fileDrop`).
  Every other drop of files goes to the window's Add Files (`DroppedFilesAction`), and an item's own window, which has
  none, refuses it.
