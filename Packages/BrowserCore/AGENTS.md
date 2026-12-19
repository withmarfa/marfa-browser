# BrowserCore

The types and protocols every package shares, and the rules that keep a person's text when a field's view, a window, a
sheet or the app ends. The root `AGENTS.md` still governs. Read this file before you add a text field that writes Marfa
data, change how a window closes or the app quits, or add a type here. `BrowserCore` does no networking.

Add a field or a type here only in a pull request that says why more than one package needs it.

## The shared types

- `Place`: where the browser is, such as home, all items, a type, a tag, a collection, a view, the bin or a section of
  Your Marfa. Search is not a place: the palette finds items and commands over the page.
- `YourMarfaSection` and `PaneProviders`: a package adds a section of Your Marfa with a static `YourMarfaSection`, and
  `AppRoot` fills `PaneProviders` with its view (`yourMarfa`) and lists it in `yourMarfaPlaces` (`YourMarfaPlace`), so
  the palette finds it by name. The Marfa mark and the palette lead only to those listed pages.
- `ItemOpening`: how an item opens: in the full pane, beside the list or in its own window.
- `ItemListing`: the protocol the shell draws a list from. The data layer implements it over `LiveList`, and over pages
  read one at a time for a saved view and the Bin.
- `ItemDocument`: the protocol the editor reads and writes one item's title and text through.
- `PictureAttaching`: a document whose item takes pictures. The data layer attaches each picture as a file item and
  gives the reference the editor writes into the text.
- `DroppedFilesAction` (`EnvironmentValues.addDroppedFiles`): a browser window's Add Files for files dropped on it. The
  editor hands on every drop of files except pictures it puts in the text.
- `HeadingNavigating`, `PageOutline` and `OutlineTarget`: the editor registers with its item page's `OutlineTarget`
  (the `outlineTarget` environment value) while its text shows. The panel's outline then lists the editor's own
  headings (`PageOutline`), marks the one in view and goes to one by its place. It does so only for the item the
  editor shows, and only once the editor has read its headings.
- `ShellBackend`: what the browser window asks of the data layer beyond listings and documents: types, views and tags,
  item actions, deletes, making items (`ItemMaking`), adding files, search, files, card thumbnails, counts by type and
  the reads an item's page and panel make. `MarfaShellBackend` implements it.
- `UnsavedText`: the app-wide list of text fields that write Marfa data and of work a quit waits for, and whether the
  app's Quit command is quitting.
- `UnkeptTextReport`: what a field could not keep as it went, with the text or the files that hold it. `ItemEditor`'s
  `UnkeptTextReports` shows every package's reports, so a feature package reports through `UnsavedText` and depends on
  no other.
- `ChangeReading`: what the status popover reads of the copy's sync, including the changes the Marfa has not taken.
- `AccountControl`: what the Account settings read and do. `MarfaAccount` implements it.
- `BrowserCommand` and `CommandCatalog`: the identifier, words, default shortcut and menu of a command. A package lists
  its own commands in a `commands` array, and `AppRoot` gathers every array into one catalog.
- `PageFinding` and `FindTarget`: a page that finds text in what it shows registers with its window's `FindTarget`
  (the `findTarget` environment value) as it appears, and the shell's Edit > Find commands act on it. `ItemEditor`'s
  note and the shell's PDF viewer each draw their own find, so the commands live in the shell. Both search new words
  through `FindTyping`, after the same pause.
- `ThisMacHelper`, `ThisMacConnectorHost` and `ThisMacNeed`: what a plugin needs of a program on this Mac, which
  `Setup` looks after and a plugin's page in `OwnerPages` shows. Each helper says what a plugin needs of it, in the
  words of the page's next-step line, and the page asks the helpers in the order `OwnerSurface` lists them. The
  connector host also says how it stands and links a host to the open Marfa, installing one through `LocalPrograms`
  when this Mac has none. `AppRoot` makes the `Setup` side and gives it to `OwnerSurface`.
- `ThisMacAppleBridge`, `ThisMacBridgeState` and `ThisMacBridgeStanding`: the Apple bridge the app carries, which
  `Setup`'s `AppleBridge` runs and the page of a plugin that reads an Apple app shows: how the bridge stands, what the
  plugin needs of macOS and of the app, and its approval, whose key reaches the Marfa only in memory.
- `AppPreferences`: the keys and value types of the app's own settings, stored in `UserDefaults`.
- `FontCatalogue`: the font families an item's text can be set in, and the family a stored choice draws in when it is no
  longer installed.
- `WindowOrder`: the order a set of windows was used in, and `tracksWindow(in:as:)`, the one modifier that reports a
  window's appearance, activation and close to it; the sign-out question, the reports and links each keep one.
- `QuitDecision`: decides every quit, in an order that keeps the person's text (see Quit).
- `ErrorWords`: the words for a failure, so the core's own message about a copy that is filling or closed, or a call the
  person stopped, is never shown. Every package words an error through it (`Connection.reason(for:)` in `MarfaConnection`), never with
  `localizedDescription` or `String(describing:)`.
- `Words`: the words the app target and this package show (the quit alert, the Quit and Check for Updates commands, OK, and why a
  field could not keep its text). Their keys are in `Localizable.xcstrings`; add a word to the catalog and to `Words` together,
  and `WordsTests` fails when they differ. The app target types no words of its own.

## Text fields

- **Every text field that writes Marfa data registers with `UnsavedText` when it appears.** The app flushes the list
  before it quits and before it signs out, and stops if a field cannot keep its text. A text field that does not
  register loses its text on quit.
- **A field whose view goes calls `UnsavedText.letGo`** (a window closes, the app takes a sheet away, a popover goes, a
  page changes). It saves what the field holds within the list's time limit, and never simply unregisters.
- **A field that cannot keep its text stays registered** and is reported at once through `UnkeptTextReports`, with the
  text it held and Copy Text. A quit, a sign-out or Close Marfa lists it until the person reads the report. A save that
  lands after the time limit takes the field off the list and takes its report back: a report on screen then says the
  text is saved, and one not on screen goes.
- **A field that may hold a secret, such as an owner page's draft, is reported without its text.**
- **A sheet's save holds the backend and the values it writes, never the window's model,** because it can run after the
  window has gone.
- **A property whose page goes is set aside in `SetAsideChanges`** instead of reported, and a save still under way
  after the time limit settles it when it answers.
- **The palette's Return on words that match nothing registers the words as typed with `UnsavedText` until the item
  exists;** a failed make reports them through `letGo`. The palette never reopens.
- **Only what holds nothing to keep lets go without a save:** Cancel (or Escape) on a sheet, Escape on a property's
  control, Discard on a set-aside change, Discard on a new item's page (after its question), an owner page with no
  draft, and the tag picker.
- **The tag picker's text is a search, not data,** so the picker going, or Done on the Add Tag sheet, keeps none of it.
  The picker registers only while a tag write the person chose (Add as New Tag or a row) is under way, so a quit, a
  sign-out or the picker going waits for that write or reports it, and never sends it again.
- **A new item's page never adds by itself:** when it goes any other way, what was typed is reported. From the start of
  Add until the page goes, nothing on it can be changed (`NewItemModel.isLocked`). Cancel is dimmed and nothing offers
  Discard, which cannot stop the create: a leave waits for the Add and goes ahead once the item exists, a window closes
  without asking, and a failed Add unlocks the page with why.

## Window close and sheets

- **Every window close goes ahead and never waits for a save,** because SwiftUI cannot make a close wait for async work.
  Each field saves as its view goes (above), and the editor's rules for what it tells the person are in
  `Packages/ItemEditor/AGENTS.md`.
- **Escape on a sheet is the person's choice, so it keeps nothing.** SwiftUI dismisses the sheet through its binding
  without running Cancel, so a sheet with text is presented through `ShellSheets.dismissing(_:)`, which cancels the
  shown sheet (`ShownSheet`) before its view goes. The app takes a sheet away without that binding, so its view going
  saves. On macOS 27 a window with a sheet cannot close, so a sheet goes with no button only by Escape, Close Marfa, a
  sign-out or a quit, and the last three save every field first.

## Quit

- **A quit is never refused without a word.** A SwiftUI alert, confirmation dialog or sheet with more than one button
  refuses a quit silently, so every alert and confirmation dialog a quit can meet in the browser and item windows
  carries `.dialogPreventsAppTermination(false)`, and every sheet `.presentationPreventsAppTermination(false)` in its
  content. A quit ends such a dialog without running a button, as a dismissal does.
- **A report's alert is only hidden** (`UnkeptTextReports.hideForQuit`), stays registered so the quit's alert lists it,
  and shows again when the quit stops (`UnsavedText.quitStopped()`).
- **The name, tag and change-type sheets never refuse a quit** (`quitEndsSheet()`): the quit saves what they hold first,
  and ending one is not the person's dismissal, so its view shares that save. A name sheet's saves share one key, a new
  item's ID.
- **A quit waits for work under way in a window, and stops with why when it does not finish**
  (`UnsavedText.registerWork(_:outOfTime:finish:)`). The work finishes while the text saves, within the same patience,
  and what did not finish is listed in the quit's alert (`FlushReport.unfinished`), named by its kind. Work that
  outlasts the patience gives its own words: that it is still running, and what Quit Anyway leaves undone. A delete is
  work while it runs, so its progress sheet never refuses a quit: the quit waits, and a delete that fails or outlasts
  the patience stops it. The Add Files dialog is work: the quit waits for files being added and stops while files
  chosen are not added; with none left to add, it goes ahead. Only a quit asks work to finish, never a text flush, so a
  delete that saves text first never waits on itself.
- **The app owns the Quit command and the quit Apple Event** that the Dock, a logout, a script and Sparkle's Install and
  Relaunch send, because SwiftUI shows a window's `dismissalConfirmationDialog` before the delegate, and its Close
  quits with no flush. `QuitDecision` decides every quit in its order, `AppRoot.quit(answer:)` starts it and sets
  `UnsavedText.quitting`, which keeps every window's own dialog away, and `AppDelegate` owns `AppRoot` so a quit has
  the text fields from launch. How the quit is timed is in the comments on `AppRoot.quit(answer:)`.
- **The quit's answer reaches AppKit once** (`UnsavedText.quitStarted(answer:)`): Don't Quit, or a quit that
  `terminate(_:)` returns from because a sheet refused it, answers canceled, which also stops a logout.
- **Quit Anyway calls `UnsavedText.wentAhead()`,** so no window asks again on the way out; Don't Quit calls
  `quitStopped()`.
- **While Marfa installs, a quit first asks whether to stop the install** (`QuitDecision.Work`, over `LocalPrograms`).
  Once the quit goes ahead it stops the install and replies only after the install's programs have ended.

## Waits and alerts

- **A wait for a task against a time limit uses `TaskWait`,** never a hand-written continuation race. Its timer runs on
  the caller's actor, so a busy main actor delays the limit as it delays the answer.
- **An alert with no window to hold it goes through `BrowserDesign`'s `StandaloneAlert`,** which runs it from a timer
  so other main-actor work goes on. Nothing else calls `runModal()`. A question a quit must answer keeps the alert's
  `StandaloneAlert.Handle`, so the quit can end it.
