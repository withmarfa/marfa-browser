# ItemEditor

The editor for an item's title and text: the session that saves it, the web view host, the formatting bar and the page
(`Page/`). The root `AGENTS.md` still governs. Read `Packages/BrowserCore/AGENTS.md` too, for the rules every text field
shares.

`ItemEditor` reads and saves one item only through `ItemDocument`, and registers its title and its body each with
`UnsavedText`. Every rule here keeps a person's text.

## Holding and saving text

- **Text is held byte for byte.** An item opened and left alone is never saved, and two texts that differ only in how a
  character is composed are different texts.
- **A save sends each changed part on the version it was read at,** or on a later version that is known to leave the
  part unchanged. Two parts go in one edit only when they are on one version.
- **Every `SaveOutcome` has a visible result.** Held or refused text stays in the editor and in a file (`TextRescue`).
- **Every state change of `EditorSession` runs as one job on its serial queue** (`serially`). A job never awaits another
  job, which deadlocks.
- **A change made elsewhere never replaces unsaved typing.** One item open in two windows saves through the Marfa's
  merge, never over the other's text.
- **Text from the page carries the number of the showing it was typed into,** and is saved on that showing's version, so
  text typed before a newer showing is merged or kept as a copy, never written over the newer text.
- **The page reports changes, never the whole body, as typing goes** (`PageText`). When a report is out of turn or does
  not fit, never guess: take no report of that showing until the page sends its whole text (`resendText`).
- **Read where links stand off the main actor,** since a long body stalls the window, and only through the core
  (`AuthoredLink.contexts(of:in:)`), because `\|` in a table cell is the table's bar.

## Save answers

- **Raise the version the next save is based on only to the one the write itself made** (`saved(version:)`). Take up a
  later change from `ItemDocument.updates()`.
- **An answer with no version gives the version the save was based on.** The editor then reads the item, and takes the
  copy's version only when the copy holds exactly the saved text. Match a settlement to its part by text, never by
  version.
- **`merged(version:fields:)` counts as saved.** The item keeps the text the save sent, at a version that can be more
  than one past the version the save read.
- **`queued` text counts as kept,** online too, and its answer comes later as a `SaveSettlement`. Once the editor has
  closed, a refusal stays in the working copy's queue, and the status popover lists it.
- **Text typed while an earlier save waits in the queue goes to the queue too, each field in an edit of its own.** The
  core moves an edit onto a copy that the earlier save becomes only when the edit changes nothing but the fields the
  copy keeps.
- **After a save is kept as a copy, text typed since in a copied part goes to a file,** never to the item on the version
  the copy was made from, until the person opens the copy or shows the item's text. When the answer does not say which
  parts were copied, hold every part. Do not read the copy to find out: it can show sent text it does not hold.

## Where the item stands

- **An item moved to the Bin while open keeps its editor,** which sends nothing, keeps what is typed in a file and saves
  on restore. An item opened in the Bin shows no editor.
- **An item deleted elsewhere replaces the editor** with an empty state that names the file holding any text not saved.

## Text not kept

- **`EditorSession.unkeptText` is the one list of text the Marfa does not hold.** The close dialog, every flush and the
  report after a close read it.
- **A piece is acknowledged only when the person answers something that named it and its file:** Quit Anyway, a button
  on a report, or Dismiss on its notice. A notice that only shows, being told by a flush, and Close in the close dialog
  acknowledge nothing.
- **Text that changes or goes to a new file needs a new answer, and text in no file is never acknowledged.**
- **Every text written to a file is a new file.** The app removes one only when the field's text is saved or a newer
  draft replaces it, and only while the file holds, byte for byte, what the app wrote. A notice never names a removed
  file.

## Leaving an item and closing a window

- **Leaving an item locks the editor first, then saves until nothing typed meanwhile is unsent,** then reports what it
  could not save.
- **Flushing one field never cancels the other's pending save.** When the page cannot hand its text over, the body the
  session already holds is still saved.
- **A page still loading for the first time is not asked for text,** because it has shown nothing to type in, so a close
  waits for no page. One that loads again after its process ended is still asked.
- **A field with text neither acknowledged nor told of stays registered after its editor goes,** until a flush whose
  report the person sees names it.
- **A stopped session sends nothing.** It no longer hears of newer versions, so a save could write over text saved
  since.
- **Every window close goes ahead and never waits for a save.** `EditorSession.reportAfterClosing()` then reports text
  that could not be saved, in the window active last or in an alert of its own. A report never says the text is still in
  the editor.
- **A report counts as read only when the person dismisses it with a button,** or chooses Quit Anyway in an alert that
  listed it, because its window can be minimized, hidden or on another Space.
- **The close dialog names no file,** because SwiftUI does not redraw a dialog's message while it shows and a file can
  be written meanwhile. That is why Close acknowledges nothing. Its `shouldPresent` can be stale, and then the report
  after the close tells the person.

## The title

- **The page draws the title's field; `EditorSession` holds the title** and registers it. The app sends the heading's
  sizes and colors from the design tokens (`EditorHeading`), so the page copies none by hand.
- **The page keeps the title byte for byte.** A `<textarea>` gives a CR and a CRLF back as an LF, so the page applies
  only what the person changed (`applyEdit`). Text an input method is composing is not the title until it is committed.
- **Never set the page's title over a change on its way.** A flush asks for the title first (`handOverTitle`), and a
  title changed elsewhere is offered (`offerTitle(_:replacing:)`). Only the first showing and Show the Item's Text set
  it outright.
- **An item whose type has no title field never saves a title** (`ItemText.hasTitleField`). A title typed before the
  editor learned this goes to a file, and a `title` property the item already holds is left as it is.
- **`ItemHeading` stands in for the heading while the page loads.** `EditorHeadingPlaceTests` holds the two to within a
  point, so change them together.

## The page and the Editor settings

- **After a change to the page, build it and commit the built file.** The app's build uses `Sources/ItemEditor/Editor/`
  and needs no Node, and CI fails when the file differs. In `Page/`, run:

  ```sh
  pnpm install --frozen-lockfile && pnpm format:check && pnpm typecheck && pnpm test && pnpm build
  ```

- **`@withmarfa/inkkit` is pinned exactly.**
- **`Page/bridge-messages.json` is the one list of what the page and the app say to each other.** Both sides test
  against it.
- **Find only selects and highlights,** so it never changes the text or marks it unsaved.
- **Editor settings change only how text is drawn, or what is typed from then on.** Smart Quotes and Dashes and Continue
  Lists never touch text loaded, pasted or already in the item.
- **WebKit's own word changes stay off** (smart quotes and dashes, text replacement, spelling correction), for the title
  too, and the right-click menu offers no way to turn them on. They follow the Mac's keyboard settings and know nothing
  of Markdown.
- **Edit > Undo follows InkKit's history while the text holds the keyboard** (`TypingSurface.typingHistory`), so an edit
  made by a script, such as a picture, is undone too. The title's field keeps WebKit's undo.

## Pictures in the text

- **A pasted or dropped picture is a file item attached to the item,** queued with its `attached-to` edge before the
  page writes the embed, so it works offline. The embed names it by title, which Marfa looks up among the item's
  attachments first.
- **Refuse, with why, before anything is attached.**
- **A picture attached but left out of the text is reported with the embed to paste.**
- **A drop that the text does not take goes to the window's Add Files** (`DroppedFilesAction`), which an item's own
  window lacks.
