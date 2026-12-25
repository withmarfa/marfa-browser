# BrowserCore

The types and protocols every package shares, and the rules that keep a person's text when a field's view, a window, a
sheet or the app ends. The root `AGENTS.md` still governs.

## Shared types

- **Add a field or a type here only in a pull request that says why more than one package needs it.**
- **Word every failure through `ErrorWords`** (`Connection.reason(for:)` in `MarfaConnection`), never with
  `localizedDescription` or `String(describing:)`, which show the core's own message.
- **A feature package reports text it could not keep through `UnsavedText`,** never by depending on `ItemEditor`, whose
  `UnkeptTextReports` shows every package's reports.
- **A page that finds text registers with its window's `FindTarget`** as it appears, so the shell's Edit > Find commands
  act on it.
- **The app target types no words of its own.** They are in this package's `Words`.

## Text fields

- **Every text field that writes Marfa data registers with `UnsavedText` when it appears.** A quit and a sign-out flush
  the list first, and stop if a field cannot keep its text.
- **A field whose view goes calls `UnsavedText.letGo`,** which saves within a time limit. It never simply unregisters.
- **A field that cannot keep its text stays registered** and is reported at once, with its text to copy, until the
  person reads the report. A save that lands after the time limit takes the report back.
- **A field that may hold a secret, such as an owner page's draft, is reported without its text.**
- **A sheet's save holds the backend and the values it writes, never the window's model,** because it can run after the
  window has gone.
- **A property whose page goes is set aside in `SetAsideChanges`** instead of reported.
- **The palette's Return on words that match nothing registers the words as typed** until the item exists. A failed make
  reports them; the palette never reopens.
- **Only what holds nothing to keep lets go without a save:** Cancel or Escape on a sheet, Escape on a property's
  control, Discard on a set-aside change, a confirmed Discard on a new item's page, an owner page with no draft, and the
  tag picker.
- **The tag picker's text is a search, not data.** The picker registers only while a tag write the person chose is under
  way, so a quit, a sign-out or the picker going waits for that write or reports it, and never sends it again.
- **A new item's page never adds by itself.** When it goes any other way, what was typed is reported. From the start of
  Add nothing on it can change or be discarded (`NewItemModel.isLocked`), because Discard cannot stop the create; a
  failed Add unlocks it with why.

## Window close and sheets

- **Every window close goes ahead and never waits for a save,** because SwiftUI cannot make a close wait for async work.
  Each field saves as its view goes.
- **Escape on a sheet is the person's choice, so it keeps nothing; the app taking a sheet away saves.** SwiftUI's Escape
  dismisses through the binding without running Cancel, so present a sheet with text through
  `ShellSheets.dismissing(_:)`, which cancels it before its view goes.
- **On macOS 27 a window with a sheet cannot close.** Close Marfa, a sign-out and a quit still take the sheet away, and
  save every field first.

## Quit

- **A quit is never refused without a word.** A SwiftUI sheet, and an alert or confirmation dialog with more than one
  button, refuses a quit silently. Give every alert and confirmation dialog a quit can meet
  `.dialogPreventsAppTermination(false)`, and every sheet's content `.presentationPreventsAppTermination(false)`.
- **A quit ends such a dialog without running a button,** as a dismissal does. On a name, tag or change-type sheet that
  is not the person's dismissal, so the quit saves what the sheet holds first (`quitEndsSheet()`).
- **A report's alert is only hidden by a quit** (`UnkeptTextReports.hideForQuit`). It stays registered, so the quit's
  alert lists it, and shows again when the quit stops.
- **Register work a quit must not cut short** with `UnsavedText.registerWork(_:outOfTime:finish:)`, as a delete and the
  Add Files dialog do. The quit waits within the same patience as the text, then says what did not finish and what Quit
  Anyway leaves undone.
- **Only a quit asks work to finish, never a text flush,** so a delete that saves text first never waits on itself.
- **The app owns the Quit command and the quit Apple Event** (the Dock, a logout, a script, Sparkle's Install and
  Relaunch). SwiftUI shows a window's `dismissalConfirmationDialog` before the delegate hears of a quit, and its Close
  quits with no flush. Send every quit through `AppRoot.quit(answer:)`, and read its comments before you change the
  order or the timing.
- **The quit's answer reaches AppKit once.** Don't Quit, and a `terminate(_:)` that returns because a sheet refused it,
  answer canceled, which also stops a logout.
- **Quit Anyway calls `UnsavedText.wentAhead()`,** so no window asks again; Don't Quit calls `quitStopped()`.
- **While Marfa installs, a quit asks first,** then stops the install and replies only after its programs have ended.

## Waits and alerts

- **A wait for a task against a time limit uses `TaskWait`,** never a hand-written continuation race.
- **An alert with no window to hold it goes through `BrowserDesign`'s `StandaloneAlert`.** Nothing else calls
  `runModal()`, which holds the main queue. A question a quit must answer keeps the alert's `StandaloneAlert.Handle`, so
  the quit can end it.
