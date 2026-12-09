# AGENTS.md

Marfa Browser is a Mac app for browsing, reading, editing and looking after one person's [Marfa](https://marfa.so). It is
built only on the [marfa-swift](https://github.com/withmarfa/marfa-swift) package, and adds no layer of its own beyond
what the app's capabilities need: the package owns the connection, the local copy, sync and the queue of writes, and the
app shows them and lets a person act on them. It is built for macOS 27 on Apple silicon, signed with a Developer ID and
updated by Sparkle. The repository was made from `withmarfa/marfa-swift-app-template`.

The app is in early development. Treat the existing code as a foundation that parallel work builds on, and read this file
before you change anything.

## Layout and ownership

The app target is the composition root. Each area of the app is one local Swift package, so work on two areas never
changes the same file. **A package never depends on the app**, and it reaches another package only through the types in
`BrowserCore`.

| Path | What it holds |
| --- | --- |
| `App/` | The app target: `AppMain`, `AppRoot` (makes the connection, builds `BrowserServices` and gives each package what it needs), `ContentView`, `Info.plist`, the entitlements and the asset catalog. Keep it thin. |
| `Packages/BrowserCore/` | The types and protocols every package shares: `Place`, `ItemOpening`, `ItemListing`, `ItemDocument`, `ShellBackend`, `UnsavedText`, `UnkeptTextReport`, `ChangeReading`, `AccountControl`, `BrowserCommand`, `AppPreferences`, `FontCatalogue` and `BrowserServices`. It does no networking. |
| `Packages/BrowserDesign/` | The design system: the tokens (colors, text styles, spacing, sizes, radii and shadows), the words of the shared parts and of more than one screen as a String Catalog, the icons, and the custom parts that screens share. It depends on nothing. |
| `Packages/MarfaConnection/` | The data layer: opens a Marfa, signs in and out, and implements `ItemListing`, `ItemDocument`, `ShellBackend` and `AccountControl` over the package's `LiveList` and `WorkingCopy`. Its live suites (`Live*Tests`) run only against a test Marfa that the environment names (see Live tests), because the package's fake copy cannot send a write or preview a delete, trash or purge. |
| `Packages/BrowserShell/` | The browser window: its bar, the lists, how an item opens, the window before its Marfa opens, and the app's commands. Also the panel (`Anywhere/`) that shows the palette and Quick Add over another app, on a shell model with no window. |
| `Packages/ItemEditor/` | The editor for an item's title and text: the session that saves it, the web view host, the formatting bar, and the page (`Page/`) with its built file in `Sources/ItemEditor/Editor/`. |
| `Packages/ItemLinks/` | `marfa://` links and the setting for where Marfa links open. |
| `Packages/AppSettings/` | The settings window. |
| `Packages/OwnerPages/` | The models for looking after the owner's Marfa: types, sign-ins, apps and keys, plugins, health and folders. They have no views until the views are built, so only This Mac is a page of Your Marfa today and nothing in the app leads to another. |
| `Packages/Setup/` | The setup window: signing in, setting up a Marfa on this Mac and claiming one elsewhere (`SetupFlow`, `SetupView`); This Mac, the page of Your Marfa that looks after Marfa and the connector host on this Mac (`ThisMacPage`, adding `YourMarfaSection.thisMac`); and `LocalPrograms`, the app-wide holder of those programs and of every install, update, stop and removal under way on them, over marfa-swift's `MarfaInstall`. `AppRoot` gives it the sign-in, the address check, the open Marfa and closing a Marfa (`SetupServices`, `ThisMacContext`). |
| `Packages/LiveScreens/` | A test-only package that draws the browser's real screens offscreen with the data of a live test Marfa, light, dark and offline, so they can be set beside the design. It runs only when its environment names a test Marfa. |
| `Packages/Updates/` | The updater: Sparkle's standard controller, made only for a build that carries a feed and a key. |
| `Config/` | The build settings: `Base`, `Debug` and `Release`, and `Distribution/`. `Config/Local.xcconfig` is git-ignored. |
| `Scripts/` | `configure`, `lint.sh`, `check-rules.sh`, `check-workflows.sh`, `check-pins.sh`, `check-build.sh`, `check-build-warnings.sh`, `lucide-icons.py`, the CI scripts and `release/`. |
| `MarfaBrowser.xcodeproj` | The Xcode project. It uses synchronized folders, so a new file in `App/` joins the target without a project edit. |
| `MarfaBrowser.xcworkspace` | The project and every package. Its shared scheme, `MarfaBrowser Tests`, builds the app and runs every package's tests in one build (the project's `MarfaBrowser` scheme is the one to run and archive; the names differ because `xcodebuild` cannot tell two schemes of one name apart). A project alone cannot run a local package's tests, so a new package or test target is added to the workspace and to that scheme's build and test actions. |

Dependencies between packages are fixed in each `Package.swift`: `MarfaConnection`, `BrowserShell`, `ItemEditor`,
`ItemLinks`, `OwnerPages` and `Setup` depend on `BrowserCore`, and `AppSettings` depends on `BrowserCore` and
`ItemLinks`. Any package that draws a screen may also depend on `BrowserDesign`, which depends on no other package. The
test-only `LiveScreens` also depends on `BrowserShell`, `ItemEditor` and `MarfaConnection`. Add no other dependency
between two feature packages (`lint.sh` checks): put the type or protocol in `BrowserCore` and let `AppRoot` connect them.

### The shared types

- `Place`: where the browser is, such as home, all items, a type, a tag, a collection, a view, the bin or a section of
  Your Marfa. Search is not a place: the palette finds items and commands over the page. A package adds a section of
  Your Marfa with a static `YourMarfaSection` of its own, and `AppRoot` lists it in `PaneProviders.yourMarfaPlaces`
  (`YourMarfaPlace`), so the palette finds it by name. The Marfa mark and the palette lead only to those listed pages.
- `ItemOpening`: how an item opens: in the full pane, beside the list or in its own window.
- `ItemListing`: the protocol the shell draws a list from. The data layer implements it over `LiveList`, and over pages
  read one at a time for a saved view and the Bin, which it reads from the server.
- `ItemDocument`: the protocol the editor reads and writes one item's title and text through.
- `ShellBackend`: what the browser window asks of the data layer beyond listings and documents: types, views, tags,
  item actions, deletes, making items (`ItemMaking`: one queued create with an ID made on this Mac) and adding files,
  search, files, card thumbnails, counts by type, and the reads an item's page and panel make.
  `MarfaShellBackend` implements it.
- `UnsavedText`: the app-wide list of text fields that write Marfa data, and whether the app's Quit command is
  quitting, which any field that asks before its window closes reads. `letGo` saves a field whose view went and hands
  what it cannot keep to `tellNotKept`.
- `UnkeptTextReport`: what a field could not keep as it went, with the text or the files that hold it. `ItemEditor`'s
  `UnkeptTextReports` shows every package's reports, so a feature package reports through `UnsavedText` and depends on
  no other.
- `ChangeReading`: what the status popover reads of the copy's sync: the first catch-up, the counts and the changes the
  Marfa has not taken, with Send Again where a second send can clear them. `MarfaChanges` implements it.
- `AccountControl`: what the Account settings read and do: the Marfa signed in to, its permissions and unsent
  changes, the sizes of the files kept on this Mac and of the copy's own store, Clear, Allow More, Sign Out and an export. `MarfaAccount`
  implements it.
- `BrowserCommand`: the identifier, words, default shortcut and menu of a command. It is a struct of static values, so a
  package adds its own commands in an extension and lists them in its own `commands` array.
- `AppPreferences`: the keys and value types of the app's own settings, stored in `UserDefaults`.
- `FontCatalogue`: the font families on this Mac that an item's text can be set in, and the family a stored choice
  draws in when it is no longer installed. The Editor settings list it, and the editor draws an item's text from it.

### The editor

`ItemEditor` reads and saves one item only through `ItemDocument`, and registers its title field and its body each with
`UnsavedText`. Any new text field that writes Marfa data registers too. The rules that keep a person's text:

- Text is held byte for byte. An item opened and left alone is never saved, and two texts that differ only in how a
  character is composed are different texts.
- A save sends only the part that changed, based on the version that part was read at. Every `SaveOutcome` has a visible
  result: text that is held or refused stays in the editor and in a file (`TextRescue`) and the person can copy it or try
  again.
- Every state change of `EditorSession` runs as one job on its serial queue (`serially`). Typing never waits, and a job
  never awaits another job, which deadlocks (`serially` asserts so). The jobs keep each part's saves in a `PartLedger`
  and what the person was told and answered in a `TellingLedger`, values with one method for each outcome.
- A change made elsewhere to the open item never replaces unsaved typing, and one item open in two windows saves through
  the Marfa's own merge, never over the other window's text.
- A link is read by the core where it stands (`AuthoredLink.context`), because `\|` in a table cell is the table's bar.
  Reading where the links stand runs off the main actor, because a long body takes long enough to stall the window.
- Each report from the page, and the text it hands over when asked, carries the number of the showing it was typed
  into, and the session remembers the version each recent showing was based on. Text from a showing the page has since
  replaced is saved on that showing's version, so the Marfa merges it or keeps it as a copy and never writes it over the
  newer text.
- `SaveOutcome.saved(version:)` is the version the write itself made. The editor raises the version it bases its next
  save on only to that one, and takes up a later change it heard of meanwhile from `ItemDocument.updates()`. When the
  answer carries no version, the data layer gives the version the save was based on; the editor then reads the item, and
  takes the version the copy holds when the copy holds exactly the saved text, so its next save is not taken for a
  conflict. A settlement for text other than the part's queued text answers older text, so it only raises the version:
  newer text is queued, or was answered or refused since. Version never decides it, because an answer with no version
  gives the base version.
- `SaveOutcome.merged(version:fields:)` means the Marfa settled a collision on a field the save sent by the type's merge
  policy, under which the item keeps the text the save sent, at a version that can be more than one past the version the
  save read. The editor treats it as `.saved`. The answer's fields are the item type's names, so the editor does not
  read them.
- A save the data layer has not heard back on within its patience is `.queued`, online too, and its answer comes as a
  `SaveSettlement`. Queued text counts as kept, and its answer is kept until the editor has it or closes. An answer
  that comes after the editor of the item closed reaches no editor: a refusal then is left in the working copy's
  queue, and the app does not yet show it
  (withmarfa/marfa-browser#14).
- The editor learns from a document that reports where its item stands (`DocumentPresenceReporting`) when the item has
  not reached this Mac yet, so a read that fails then shows "Not on This Mac Yet", and when it is deleted while open.
- An item in the Bin has nothing to edit, so the item page shows no editor for an item opened there
  (`ItemPageView.showsEditor`). An item moved to the Bin while its editor is open keeps that editor, which holds what
  was typed and says it can't be saved, as for an item deleted elsewhere. When the item is restored, the editor saves
  that text to it, lets its file go and takes the notice down.
- Every text written to a file is a new file of its own. A newer draft of the same field from the same editor replaces
  that editor's earlier file for the field, and that file is removed once the field's text is saved. A rescue file is
  removed only while it holds, byte for byte, what the app wrote: one the person changed, or one the app cannot read,
  stays where it is, and once its text is saved a notice that named it still does. Otherwise a notice names the file
  that holds its text now, never one that was removed.
- **Text not kept has one rule.** `EditorSession.unkeptText` is the one list of text the Marfa does not hold: each
  piece has its field, its text, why it is not kept (`reason`, which never says where the text is) and the file that
  holds it byte for byte as it is now, if one does. The close dialog, every flush and the report after a close read
  this list. A piece is acknowledged only when the person answers something that named it and its file: Close in the
  dialog (only the pieces that dialog showed, `CloseQuestion`), Quit Anyway (`UnsavedText.wentAhead()`, which reaches
  `EditorSession.quitConfirmed()`, for the pieces the quit's flush named), OK or Show in Finder on a report, or Dismiss
  on the notice that names it. A notice that only shows acknowledges nothing. Text that changes, or goes to a new file,
  after it was acknowledged needs a new answer, and text in no file is never acknowledged. `hasTextNotKept` is true
  while some piece is not acknowledged. While the editor shows, a flush the person sees fails for every piece not
  acknowledged, naming the item, the field, the reason and the file, so after Don't Quit the next quit asks again. A
  flush whose caller says it shows the report (`reportShown`, which Allow More sets false) counts as having told the
  person, so a session that stops afterwards does not report the same text again, but it is not an acknowledgement.
- Leaving an item locks the editor first, then saves again until nothing typed meanwhile is unsent, then reports at once
  what it could not save, as a window close does (the pane going calls `EditorSlot.clear()`, which closes the
  editor). Flushing one field never cancels the other's pending save. A page that cannot hand its text over is asked
  once, and the body the session already holds is still saved. A page that has not taken in the text yet, such as one
  still loading for the first time, has shown nothing to type in, so it is not asked, and a close then waits for no
  page. The page has taken in
  the text once its `load` call answers, or fails in the page; a page that loads again after its process ended is
  still asked. Text that could not be saved goes to a file, and a field whose text the person has neither acknowledged
  nor been told of stays registered with `UnsavedText` after its editor goes, until a flush whose report the person
  sees names it. So does text that leaving puts in a file, such as text held for a copy or a late
  report the Marfa refuses, since the notice that names the file closes with the editor. A stopped session sends
  nothing: it no longer hears of newer versions, so a save from it could write over text saved since. A pane that goes
  before its editor is made makes none.
- Every window close goes ahead, and never waits for a save: SwiftUI cannot make a close wait for async work. When the
  editor's pane goes, such as when its window closes, the editor saves as it does when leaving an item
  (`EditorModel.close()`), and the save finishes after the window has gone. Text that cannot be saved goes to a file,
  and the person is told at once: `EditorSession.reportAfterClosing()` flushes the fields it left registered as a report
  the person sees, and `UnkeptTextReports` shows the report in the window active last (a browser window or an item
  window), or in an alert of its own when no window is open. The alert names the item, the field, why and the file, and
  offers Show in Finder. It never says the text is still in the editor, since the editor has gone. A report moves to
  another window, or to an alert of its own, when the window that shows it closes, so it is never lost. That window may
  be minimised, on another Space or hidden, so a report counts as read only when the person dismisses it with one of its
  buttons, or chooses Quit Anyway in a quit's alert that listed it: until then it is registered with `UnsavedText`, and
  a quit, a sign-out or closing the Marfa asks and lists it. Once it is read, the next quit does not ask again; text
  that could not go to a file never counts as kept.
- Every other text field does the same as its view goes (a window closes, the app takes a sheet away, a popover goes,
  a page changes): it calls `UnsavedText.letGo`, which saves what the field holds within the list's time limit. A field that cannot keep its
  text stays registered and is reported at once through `UnkeptTextReports`, with the text it held and Copy Text, and
  stays listed by a quit, a sign-out or Close Marfa until the person reads the report. A save that lands after the time
  limit takes the field off the list and takes its report back: a report on screen then says the text is saved, and one
  not on screen goes. A field that may hold a secret, such as an owner page's draft, is reported without its text. A
  sheet's save holds the backend and the values it writes, never the window's model, because it can run after the
  window has gone. A property whose page goes is set aside in `SetAsideChanges` instead of reported, and a save still
  under way after the time limit settles it when it answers.
- The palette's Return on words that match nothing registers the words as typed with `UnsavedText` until the item
  exists; a failed make reports them through `letGo`. The palette never reopens.
- Only what holds nothing to keep lets go without a save: Cancel (or Escape) on a sheet, Escape on a property's control,
  Discard on a set-aside change, Discard on a new item's page (after its question), an owner page with no draft, and
  the tag picker. Text typed into the tag picker is a search, not data, so the picker going, or Done on the Add Tag
  sheet, keeps none of it. The picker registers only while a tag write the person chose (Add as New Tag or a row) is
  under way, so a quit, a sign-out or the picker going waits for that write or reports it, and never sends it again. A
  new item's page never adds by itself: when it goes any other way, what was typed is reported. From the start of Add
  until the page goes, nothing on it can be changed (`NewItemModel.isLocked`), so nothing typed then is taken and lost.
  Cancel is dimmed and nothing offers Discard, which cannot stop the create: a leave waits for the Add and goes ahead
  once the item exists, a window closes without asking, and a failed Add unlocks the page with why.
- Escape on a sheet is the person's choice, so it keeps nothing. SwiftUI dismisses a sheet on Escape by setting its
  binding to `nil`, without running its Cancel button, so a sheet with text is presented through
  `ShellModel.dismissing(_:)`, which cancels the shown sheet (`ShownSheet`) before its view goes. The app takes a sheet
  away without that binding, so its view going saves. On macOS 27 a window with a sheet cannot close, so a sheet goes
  with no button only by Escape, Close Marfa, a sign-out or a quit, and the last three save every field first.
- **A quit is never refused without a word.** A SwiftUI alert, confirmation dialog or sheet with more than one button
  refuses a quit silently, so every dialog a quit can meet in the browser and item windows carries
  `.dialogPreventsAppTermination(false)`. A quit ends such a dialog without running a button, as a dismissal does. A
  report's alert is only hidden (`UnkeptTextReports.hideForQuit`), stays registered so the quit's alert lists it, and
  shows again when the quit stops (`UnsavedText.quitStopped()`). The name, tag and change-type sheets and the delete
  progress sheet still refuse a quit: the quit saves a sheet's fields first, and the delete progress sheet leaves its delete under way. SwiftUI shows a window's
  `dismissalConfirmationDialog` at the start of `terminate(_:)`, before the delegate, and its Close quits with no flush,
  so the app owns the Quit command and the quit Apple Event that the Dock, a logout, a script and Sparkle's Install
  and Relaunch send (Sparkle's installer quits the app from its own process with `NSRunningApplication.terminate()`)
  (`AppRoot.quit(answer:)`; `AppDelegate` takes the event from AppKit as the app finishes launching). `QuitDecision`
  (`BrowserCore`) decides every quit in its order, and `AppDelegate` owns `AppRoot`, so a quit has the text fields
  from launch, whichever window draws first. `AppRoot.quit(answer:)` sets
  `UnsavedText.quitting`, which keeps every window's dialog away, the setup window's too, decides the quit in a task of
  its own, and calls `terminate(_:)` from a timer once the windows have drawn, so the delegate quits at once. The Apple
  Event is answered once whether the app quits is known (`UnsavedText.quitStarted(answer:)`): Don't Quit, or a quit
  that `terminate(_:)` returns from because a sheet refused it, answers it as cancelled, which also stops a logout, and
  `applicationWillTerminate(_:)` answers every event still waiting that the app quits. The quit's alerts run from a
  timer while the deciding task waits, never inside a main-actor job, so the windows behind them keep updating. Quit
  Anyway calls `UnsavedText.wentAhead()`, so no window asks again on the way out; Don't Quit calls
  `quitStopped()`. While Marfa installs, a quit first asks whether to stop the install
  (`QuitDecision.Work`, over `LocalPrograms`); once the quit goes ahead it stops the install and replies only after the
  install's programs have ended.
- A window whose editor holds text not acknowledged asks before it closes, with SwiftUI's `dismissalConfirmationDialog`
  (`EditorSession.closeQuestion`). The view takes the question once for each render and gives the same question to the
  message and to Close, so Close acknowledges only what the message named. The message names only files that hold the
  text byte for byte as it is now; text in no such file is said to go to a file when the window closes, and the report
  then names it. Anything that changed or went to a new file while the dialog was up is reported after the close.
  Cancel keeps the window open. `shouldPresent` is a plain `Bool` from the view's last render, not read again at the
  close. That is safe: when it is stale, such as text refused after that render, the close goes ahead and the report
  after the close tells the person. On macOS the dialog also shows when code dismisses the window, not only when the
  person closes it. It asks nothing while `UnsavedText.quitting` is set, since the quit's alert asks instead.
- Text typed while an earlier save of it waits in the queue goes to the queue too, on the version both were read at:
  the core moves it onto the version the earlier save makes. It never waits only in memory. Each field goes in an edit
  of its own then, because the core moves an edit onto a copy the earlier save becomes only when the edit changes
  nothing but the fields the copy keeps.
- After a save is kept as a copy, text typed since in each part that went to the copy goes to a file, never to the item
  on the version the copy was made from, until the person opens the copy or shows the item's text. The answer says
  which parts went to the copy (`SaveOutcome.keptAsCopy`'s `copied`, from the answer's strategy for each field); the
  others are saved at the answer's version, with no read, because the working copy can show sent text it does not
  hold. When the answer does not say, every part is held. A save queued before the copy follows it to the copy;
  when it lands on the item instead, the item holds that text, so saving goes on to the item and the notice says so.

- **The title is typed in the page.** The page draws the item's heading (the title's field, the line under it and a
  bookmark's link) above the text in its one scroll container, so the heading scrolls away with the text. The shell
  gives the line and the link as words (`ItemHeadingLines`), and the app sends the heading's sizes and colors from the
  design tokens (`EditorHeading`), so the page copies none by hand. `EditorSession` still holds the title and
  registers it with `UnsavedText`: the page only tells it of each change, at once (`titleChanged`). The page keeps the
  title byte for byte. A `<textarea>` gives a CR and a CRLF back as an LF, so the page takes only what the person
  changed from the field and keeps the rest of the title as the item holds it (`applyEdit`), and it says nothing of a
  title nobody changed. Text an input method is composing is not the title until it is committed. A change can still be
  on its way to the session, so the session never sets the page's title over one: a flush asks the page for the title
  first (`handOverTitle`), and a title changed elsewhere is offered (`offerTitle(_:replacing:)`), which the page takes
  only while its field holds the title the session has or the offered one, or nothing typed since the session last
  showed a title there. An offer the page does not answer in time is made again, and a page that has never shown a
  title is asked for none. Only the first showing and Show the Item's Text set the title outright. The text and the
  title show where the keyboard is with their caret and no ring: InkKit's ring round the whole text is turned off with
  its own token (`--inkkit-surface-focus-width`), and a control in the text keeps its ring. WebKit's substitutions are
  off for the title as for the text, and InkKit's act only on the text. While the page loads, `ItemHeading` stands in
  for the heading in the same place, and `EditorHeadingPlaceTests` holds the two to within a point. The page says when
  the title has scrolled out of view (`titleVisibility`), and the item's bar then shows it. A new item's page gives the item's page the caret its title held at Add (`ItemHeadingLines.titleCaret`).

The page is TypeScript over `@withmarfa/inkkit`, pinned exactly, in `Packages/ItemEditor/Page/`. Its built file is committed
in `Sources/ItemEditor/Editor/`, so a build of the app needs no Node. After a change to the page, run `pnpm install
--frozen-lockfile && pnpm test && pnpm build` in `Page/` and commit the built file: CI builds it again and fails when the
committed file differs. `Page/bridge-messages.json` is the one list of what the page and the app say to each other, and
both sides test against it.

The open item follows the Editor settings, live (`EditorTextSettings`, sent with the page's `setSettings`). The fonts, the
size and the column's width are InkKit's styling tokens on the page's root, and change only how the text is drawn. So
does the highlight's colour from Appearance, the page's own `--marfa-highlight` on the root, because InkKit has no token
for it.
Smart Quotes and Dashes, and Continue Lists, are InkKit's input preferences, which act only on what the person types as
they type it, never on text loaded, pasted or already in the item. Check Spelling sets InkKit's `spellcheck` and
WebKit's own continuous spell checking, which is off for the app until it is turned on, so the page alone marks nothing.
WebKit's own text checking that changes typed words follows the Mac's keyboard settings and knows nothing of Markdown,
so the page controller keeps it off before each page loads: smart quotes and dashes, text replacement and automatic
spelling correction. WebKit has no public API for these. The controller uses the undeclared setters, and the menu
toggles for spelling and correction (whose state it reads by validating a menu item, never toggling one it cannot
read), only when the web view answers to them, and logs a fault when one is missing. `EditorSettingsTests` fails when
WebKit stops offering them. The choices hold for every web view in the app and are saved in the app's defaults.

Add a field or a type to `BrowserCore` only in a pull request that says why more than one package needs it.

## Rules for the code

- **macOS 27 only, Apple silicon only.** Write no `#available` or `@available` for an older release.
- **Swift 6 with complete strict concurrency, and warnings are errors** in the app and in every package. The app's
  default isolation is the main actor; a package has none, so mark what needs the main actor or `Sendable`. The app and
  every package build with the same upcoming features, so a `nonisolated async` function runs on its caller's actor in
  both: `NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and `MemberImportVisibility` (the app's
  `SWIFT_APPROACHABLE_CONCURRENCY` and `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY` in `Config/Base.xcconfig`).
  Every target and test target of a new package lists the three in its `swiftSettings` with
  `.enableUpcomingFeature(_:)`. Mark work that must leave the caller's actor `@concurrent`.
- **A Debug build never touches the login keychain and never updates itself.** It signs in through the browser into
  `Keychain.memory`, which keeps the sign-in only while the app runs, or with the key in `MARFA_API_URL` and
  `MARFA_API_KEY` from the environment of a personal copy of the scheme (not Shared, so the key stays out of Git). It
  installs Marfa only into the test root that `MARFA_INSTALL_TEST_ROOT`, `MARFA_INSTALL_TEST_NAME` and
  `MARFA_INSTALL_TEST_PORT` name, never the person's own. `Config/Debug.xcconfig` empties the keychain access group
  and the update settings after `Local.xcconfig`, so a value there cannot reach a Debug build.
- **A Debug build is a separate app to macOS.** Its bundle identifier is `com.withmarfa.browser.debug` and it shows as
  "Marfa Browser Debug", so its settings, its local copies (`~/Library/Application Support/<bundle identifier>`), its
  sign-in URL scheme and its log subsystem are its own, and a build under test never reads or leaves data in the released
  app's (`com.withmarfa.browser`). Everything the app keys on its identity reads its bundle identifier or display name
  from `Bundle.main`, never a literal: the unsaved-text folder is `Application Support/<display name>/Unsaved Text`. The bundle is `Marfa Browser.app` in both configurations; the project, its schemes and the app's Swift module
  (`PRODUCT_MODULE_NAME`) keep the name `MarfaBrowser`, so quote every path to the app.
- **The version is a git tag.** `MARKETING_VERSION` stays `0.0.0`, and a release build gets its version and build number
  from the tag (`Scripts/release/version.py`).
- **Dependencies are pinned exactly:** `marfa-swift` in every package that uses it and in the project, and Sparkle in
  `Packages/Updates/Package.swift`. `Scripts/check-pins.sh` fails when they and either `Package.resolved` (the project's
  and the workspace's) disagree.
- Code comments say only what the code cannot. Public documentation follows the Google developer documentation style
  guide.

## Data rules

These protect a person's text. Every change is held to them.

- **Never drop or silently overwrite text.** A write that cannot be kept where it was meant goes where the person can get
  it back, and the person is told. A save that fails returns the text to its caller; it never discards it. The one
  exception is a connector secret or a password: the app clears it when it sends it, even if the save fails, and never
  keeps it. The person types it again.
- **An item's Markdown is held byte for byte** and is never rewritten unless the person edits it. Do not normalize line
  endings, trim whitespace, change the Unicode form or re-serialize the text on read, display, copy or save.
- **Every text field that writes Marfa data registers with `UnsavedText`** when it appears. The app flushes the list
  before it quits and before it signs out, and stops if a field cannot keep its text. A window close goes ahead: when a
  field's view goes, the field saves what it holds before it lets go (`UnsavedText.letGo`), never simply unregisters. A
  field that cannot keep its text stays registered, the person is told at once (`UnkeptTextReports`), and a later quit,
  sign-out or Close Marfa lists it until the person reads that report. Only what holds nothing to keep lets go without
  a save, as the editor's rules list. A text field that does not register loses its text on quit.
- **Lists read pages through `ItemListing`.** A list holds the IDs and reads the rows on screen and a margin around them.
  Nothing reads a whole list to count it, filter it or find an item.
- **A list keeps its place and answers a Mac list's keys from the rows on screen.** `PageView` always draws the place's
  sheet first, folded beside an item and hidden while an item fills the page, so the list's scroll position and filter
  row survive an item opening and closing. The model keeps, for each place, the item at the list's top or the row an
  item opened from, with its index (`ListSpot`), and finds it again only near that index. `ListKeys` takes a
  `ListGrid` (one column for a list, `PartSize.galleryColumns` for the gallery); Page Up and Page Down take their size
  from `ListViewport`, and type-to-select looks only at the rows the viewport asked the listing for. Option changes no
  arrow, since the HIG gives Option-Up and Option-Down no meaning in a table. A click, whose count and modifier keys
  `clicks(select:open:)` reads from its own event, selects on mouse-down, and `itemElement` gives every row and card
  the one VoiceOver element with its open and Select actions; it says open and selected as its value, never with the
  selected trait, which makes VoiceOver scroll to it on entering the list, and the rows' own container carries the
  place's name. A selected row drawn partly under the selection bar is scrolled clear of it once the list is put back
  (`RowScroll.clearSelected`, from the places the selected rows report), the list goes back to its first row when the
  filter row comes or goes while it is scrolled down, and an open item the Marfa no longer holds leaves the selection.
  The palette and Quick Add note what held the keyboard as they open and give it back as they close
  (`ShellModel.overlayClosed()`), never taking it from a field or the editor.
- **Stores and sign-ins are keyed by instance ID, with no singletons.** A connection holds no global state and shares
  nothing with another, so the app can show more than one Marfa.
- **The app has no sync driver of its own.** The package owns sync, the queue and the working copy. Show what the package
  reports, and never write a second path to the server. Every write the app queues goes through `CopyKeeping` in
  `MarfaConnection`, which the package's `CopyDriver` answers. The driver clears a write once the Marfa takes it, so
  code that reads an answer from the queue writes with `writeKeepingAnswer` and ends with `stopKeepingAnswers`. A
  trash, a purge and a view's create or delete are the copy's own calls to the server, so they fail offline.
- **The sign-in asks for the owner's access** (`Authorization.Client.owner`), because the app looks after the owner's
  Marfa. It asks for no more than that.

## Lifting from Marfa for Mac

`withmarfa/marfa-mac` is an archived Mac app for Marfa. You may read it. You may lift code from it only by rewriting the
code to this standard: strict concurrency, `ItemListing` and `ItemDocument` for data, `UnsavedText` for text fields and
no singletons. **Each pull request that lifts code says what it lifted and why the result meets this file.**

Never lift:

- its whole-library engine, which reads and holds a full library;
- its own settings sync;
- its sign-in to two Marfas;
- its extra layouts;
- the meaning of "library" as a connected Marfa. In this app, the Library is a tier of items.

## Design

Take structure from the agreed designs. For anything not yet designed, use plain system controls: standard lists,
toolbars, forms and menus. Do not invent a look, a color, an icon or a layout. Words people read in the app follow the
Writing section of Apple's Human Interface Guidelines.

`BrowserDesign` holds the design system, and a screen takes these from it:

- **Tokens:** `DesignColor` (color sets with light and dark values, and `PageWordColor` for the words of a part drawn
  in a web page), `TextStyle` (ten styles; `caption`, 10 points, is only for a card's excerpt), `Spacing`, `RowHeight`,
  `ControlWidth`, `PartSize`, `IconSize`, `PageWidth`, `Radius`, `ShadowToken`, `ControlFade` and `Motion` (the one
  duration, curve and distance for a part that comes and goes, and the shorter fade of a part used all day). Write no color and no number on a screen that a token covers. The accent is
  the system's tint, and `appAccent(_:)` sets the app's own.
- **Words:** `Words`, whose cases are the keys of `Localizable.xcstrings`, holds the words of the shared parts and of
  more than one screen. A package keeps its own words in its own `Words` and `Localizable.xcstrings`, as `BrowserShell`
  does. Type no words into a view. Add a word to a catalog and to its `Words` together. In `BrowserDesign`, a test fails
  when they differ.
- **Icons:** `Symbol` names the SF Symbols that controls use. `TypeIcon` draws an item type's icon from the Lucide name
  Marfa gives, in the color of the type's `TypeFamily`. `Scripts/lucide-icons.py` writes the Lucide drawings from the
  release that Marfa pins, and `Lucide-LICENSE.txt` beside them is Lucide's license notice.
- **Parts with no system equivalent:** `Desk`, `PageSheet` and `PageColumn` (the page on its desk), `PageContainer`
  (a page's column, scroll view and insets), the window's bar (`BarRow`, with `BarPlaces`, `BarPlaceMenu`,
  `BarSearchField`, `BarStatusButton` and `MarfaMarkButton`, and `BarSearchToggle` for the Native bar's search),
  `BottomBar` (the formatting bar, the players and the selection bar are all built on it; `bottomBar(_:)` puts an
  open bar in the middle of its page's foot and tucks a folded one into the bottom trailing corner, clear of a panel
  floated with `floatingPanel(isShown:_:)`), `SelectionBar`, `ListRow`
  and `OpeningRow` (one row fill, `rowFill(_:isHovered:radius:)`), `Panel` (with `PanelPlace`, `PanelLinks`, `Outline`
  and `Tags`), `Notice`, `FloatingNotice`, `Advice`, `SurfaceGroup` (the hairline group of Home's notices and the settings rows),
  `ItemBar` (which shows the item's title once its page has scrolled the heading out of view: a page says so with
  `scrolledItemTitle(_:)` or `itemHeading(scrollsAwayAs:)`, and the bar's owner reads it with
  `readsScrolledItemTitle(into:)`), `ItemHeading`, `Waveform` (with `WaveformScrubber`, the waveform that seeks in the audio player, and `PlayRing`, the folded player's play in its ring), `TypeTabs`, `FilterToken`, `FilterRow`, `PageTitle`, `CollectionHeading`, `CardMosaic` (a collection's card preview), the
  palette (`Palette`, with `PaletteFieldRow`, `PaletteLens`, `PaletteItemRow`, `PaletteCommandRow`, `PaletteBar` and
  `ActionsPanel`), `QuickAdd`, `AddFilesDialog`, `NewItemPlace`, `RequiredFieldRow`, `PlainTextArea` (a new item’s
  text, held byte for byte before the item exists), `ShortcutText`, a command’s keys as the Mac writes them,
  `SurfaceSection` (a heading, a `SurfaceGroup` and a caption: a section of a settings page), `SurfaceRow` (a named row,
  with `RowDetail`, `RowTile` and `RowStatus`, a dot or a small spinner and a few words; the settings window's rows are
  drawn with it) and `ChoiceRow` (a choice that leads on, in a `SurfaceGroup`), and the setup window's
  parts: `SetupWindow` (with `SetupLastLine`), `LabelField` (a field with its label inside the box), `WaitLine`,
  `Steps` and `WaitingLabel` (a command's words that give way to a spinner).
  Build such a part once in `BrowserDesign`, with previews in light and dark, and never style one on a screen. Use the
  system's control wherever
  the system has one: `StatusPopover` and `FilterEditor` are only the content of the system `popover`, and
  `fixedPanel(isPresented:onCustomise:content:)` uses the system `inspector`. An item page shows the floating `Panel`
  below `PartSize.wideDesk` and the fixed one on a desk at least that wide.
- **What Settings sets:** the `windowTint`, `interfaceStyle`, `windowBar`, `typeIconStyle`, `menuIcons`,
  `interfaceTextSize` and `appAccent` environment values. `TextStyle` follows `interfaceTextSize` in proportion to its
  13-point base (`textStyle(_:)` reads it), and so does a height or width that holds text: give such a token through
  `scaledFrame` (`height:`, `minHeight:`, `maxHeight:`, `width:` or `minWidth:`), never `frame`. An item's own text and
  title keep their own sizes. The app's own menus take their items through `menuItemIcons()`, which shows each
  command's symbol or draws the items as the Mac does (no symbol for a `Label` on macOS 27).
- **The window's bar** is one of two, as Settings > Appearance > Toolbar says (`WindowBar`). The Standard bar is the
  design's own, drawn on the `Desk` as `BarRow`: the window keeps no toolbar, its content takes the window's top, and
  `windowButtons(centredIn:room:)` moves the window's buttons into the bar with AppKit. The Native bar is the system's
  toolbar with no background, its items the same controls, over a page that fills the window. Every slot on either bar
  is always there, and a control with nothing to do is dimmed (`barFade()`; an `IconButton` fades itself), so nothing
  on the bar moves on its own. The main window has no sidebar, and never joins a window tab group, where AppKit's tab
  bar would cover the Standard bar (`BrowserWindows.add(_:)`).

To look at the parts without a window, set `BROWSER_DESIGN_RENDER_DIR` to a folder and run
`swift test --disable-keychain --package-path Packages/BrowserDesign --filter GalleryRenderTests`. To draw the
editor's formatting bar at each width, and an item's heading and text as the editor page draws them, at rest and
scrolled, set `ITEM_EDITOR_RENDER_DIR` and run the `FormattingBarRenderTests` and `EditorHeadingRenderTests` of
`Packages/ItemEditor` the same way. To draw every pane of the settings window, set `APP_SETTINGS_RENDER_DIR` and run
the `SettingsRenderTests` of `Packages/AppSettings`; the system's sidebar list is not drawn off screen. To draw the browser
window's pages (Home, the lists, the gallery, the Bin and the empty states) with made-up items, in light and dark, set
`BROWSER_SHELL_RENDER_DIR` and run the `ShellRenderTests` of `Packages/BrowserShell` the same way (`BROWSER_SHELL_ITEM_RENDER_DIR` and `ItemRenderTests` for an item's page). Set
`BROWSER_TEXT_SIZE` (in points, 11 to 24) with either to draw at another interface text size. The pages are drawn
with the Standard bar; the window's own buttons and the Native bar are the system's, so they are not drawn.
`WindowButtonsTests` (`BrowserDesign`) and `NativeToolbarOrderTests` (`BrowserShell`) check where they sit in a real
window that is never shown, and how they look is checked in the app.

To draw the same screens and the item pages with the real items of a test Marfa, set `MARFA_API_URL`, `MARFA_API_KEY`
and `BROWSER_LIVE_RENDER_DIR` (and `BROWSER_LIVE_STORE` to keep the working copy between runs) and run
`swift test --disable-keychain --package-path Packages/LiveScreens`. It only reads from the instance and opens no window.

## Sign-in

Signing in, setting up a Marfa on this Mac and claiming one elsewhere happen in the setup window (`Packages/Setup`), a
`Window` scene of its own. It opens when no Marfa is open or a sign-in has ended, and from the desk's "Use a Different
Marfa…". It reads the typed address first (`Server.checkAddress()`), so the person never chooses between signing in and
claiming, and the password and setup code are only ever typed on Marfa's own page. A Marfa it installs is claimed
through its one-time setup link (`Connection.signIn(throughSetupLink:using:)`). To draw every step without a window,
set `SETUP_RENDER_DIR` and run the `SetupRenderTests` of `Packages/Setup`.

This Mac (`ThisMacPage`, reached from the Marfa mark and the palette until Your Marfa has its sidebar) shows Marfa on this Mac when one is
installed, and the connector host always. Every install, update, stop and removal runs in `LocalPrograms`, never in the
view, so leaving the page or closing the window does not stop it, and a quit during work that must finish (installing,
updating or removing a program) asks first, then stops it and waits for it to end. Marfa updates through the server's
own update, offered only when the Marfa open in the window is this Mac's. Removing the Marfa open in the window closes
it first, as "Use a Different Marfa…" does, and the setup window shows once it is removed. The connector host's Marfa
lists it until it is asked to forget it, so a host taken off this Mac, or made for an install that did not finish, that
its Marfa still lists is kept in the app's settings, one for each Marfa, and shown with Try Again until its Marfa
forgets it. After an install that did not finish, the Marfa is asked to forget its host only when a read of the host on
this Mac says it is not linked here: when the read fails, nothing is forgotten and Try Again reads again. A quit waits
at most `forgetLimitAtQuit` (5 seconds) for that step, and the host stays on record. A Debug build
installs and removes only in the test root and test home `local-install.sh` names (`MARFA_INSTALL_TEST_HOME` for the
host, which always installs with `--no-service`), but the host's `uninstall` and `status` in plugins v0.0.29 and earlier
act on the launchd job `so.marfa.connector-host` whatever home they run with, so a Debug build refuses to remove a host
while that job is loaded. To draw every state without a window, set `THIS_MAC_RENDER_DIR` and run the
`ThisMacRenderTests` of `Packages/Setup`; set `APP_SETTINGS_RENDER_DIR` and run the `SettingsRenderTests` of
`Packages/AppSettings` to draw the settings window's panes.

`AppRoot.client(redirect:)` asks for the owner's access with `.owner(name:redirect:)`. The browser returns to the app's
bundle identifier as a URL scheme, which `App/Info.plist` claims. `App/Info.plist` also claims the `marfa` scheme with
the Editor role, in Debug and Release, so the system opens `marfa://` links in the app and a build under test can try
them. A Debug build does not take the links from an app the person chose: macOS keeps the default app for a scheme by
bundle identifier, and the app never takes the default without asking (`DefaultLinkOffer`). `AppRoot.open(url:)` is
the one call every incoming URL goes through, and `ItemLinks` decides what a link does.

## Keychain access group

`KEYCHAIN_ACCESS_GROUP` is empty by default, and the app then keeps its sign-in in the user's default keychain. A Release
build made by the release workflow gets the group from the repository variable of the same name, which gives it the
`keychain-access-groups` entitlement, and the connection package uses `Keychain(accessGroup:)`. The entitlement needs a
provisioning profile that allows the group, so a build with a group cannot be ad hoc signed. Two entitlements files exist,
`Plain` and `KeychainAccessGroup`, because an xcconfig cannot make one entitlement conditional; `ENTITLEMENTS_NAME` picks
the file.

## Build and test

Run builds with no signing and no `Local.xcconfig`, which is what CI and a stranger's clone do:

```sh
Scripts/lint.sh
xcodebuild test -workspace MarfaBrowser.xcworkspace -scheme 'MarfaBrowser Tests' -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath path/to/derived -disableAutomaticPackageResolution CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
Scripts/check-build.sh "path/to/derived/Build/Products/Debug/Marfa Browser.app"
```

That one command builds the app and every package's tests, runs the tests and leaves the Debug app in the derived data,
which is what CI does. `swift test --disable-keychain --package-path Packages/BrowserCore` (and any other package) still
works on its own, for a quick run of one package, but it builds the package's dependencies again, so CI does not use it.

Every `swift build`, `swift test` and `swift package` call takes `--disable-keychain`. Without it, SwiftPM reads
github.com credentials from the login keychain, which raises a keychain dialog on the Mac's screen. `xcodebuild` never
uses the login keychain: it builds unsigned, with the settings above.

A test of byte-for-byte text compares UTF-8 bytes (`sameBytes`, in each test target's `ByteText.swift`), never `String ==`,
which counts a composed and a decomposed "é" as equal.

Do not launch the app from an agent session: it opens a window.

### Live tests

The tests that send a write to a real Marfa skip themselves unless their environment names one. **Use a Marfa that can be
lost**: they need a key with every owner permission, and some delete items for good. `Scripts/live-tests.sh` runs them all
against a throwaway Marfa, and `live.yml` runs it weekly and on demand.

| Suite | Needs | Writes or deletes |
| --- | --- | --- |
| `MarfaConnection`: `LiveAccountTests`, `LiveCollectionReadingTests` | `MARFA_API_URL`, `MARFA_API_KEY` | Nothing on the Marfa |
| `MarfaConnection`: `LiveServerTests`, `LiveOrganisingTests`, `LivePropertyTests`, `LiveBinTests` | The same, and `MARFA_LIVE_DELETES` equal to `MARFA_API_URL` | Items, views and collections they make, for good; and the items `MARFA_LIVE_PARENT`, `MARFA_LIVE_CHILDREN` and `MARFA_LIVE_FILLERS` name |
| `LiveScreens` | `MARFA_API_URL`, `MARFA_API_KEY`, `BROWSER_LIVE_RENDER_DIR` | Nothing on the Marfa; pictures in the folder |

`xcodebuild` passes a variable to the tests only with the `TEST_RUNNER_` prefix; `swift test` passes the plain name.

## CI

`ci.yml` has five jobs and a roll-up. `Classify changes` decides whether a change can affect the build, `Lint Swift`,
`Lint workflows and scripts` and `Check the editor page` (which builds the editor page again and compares it with the
committed file) run on Linux, and `Build and test` is the only macOS job (the organization runs at most five at
once, and the runner is slow, so the job stays lean: 70 minutes at most). It builds the package code and the app once, in
one derived data folder, and the packages' tests run from that build. It builds Release only for the ad hoc archive below.
It caches the packages' checkouts and downloads (`SourcePackages`, keyed on `Package.resolved`) and never derived data.
`Scripts/check-build-warnings.sh` then reads the build's log and fails on a `warning:` in `App/` or `Packages/`, because the
compiler prints a few diagnostics as plain warnings even under `.treatAllWarnings(as: .error)`; warnings in marfa-swift and
Sparkle do not count. The roll-up is `Draft CI` on a draft, `Held CI` for Dependabot and `Full CI` otherwise; `Full CI` and
`Pull request description` are the required checks. Pin every action by commit SHA with its tag in a comment.
`Lint Swift` runs in a `swift` container named by digest in `ci.yml`: move it when the Swift release Xcode ships moves.

## Releasing

A `v*` tag runs `release.yml`. The tag must be on `main`, and **a tag publishes only once its commit's `Full CI` has
passed**: the workflow's first job, `gate` (`Scripts/release/full_ci.py`), counts only the newest `ci.yml` run that a
push to `main` started for the commit, never a pull request's. While that run, or a rerun of it, is queued or running,
or not started yet, the gate waits, asking every minute for up to 100 minutes, so a tag pushed right after a merge waits
for its CI. Once it ends, the gate passes only if its latest attempt's `Full CI` job succeeded. `gate` holds no environment and reads no secret, and every other job waits for it through
`needs`, so nothing that can read a secret runs first. When the gate refuses a tag whose `Full CI` later passes, such as
on a rerun of the commit's CI, rerun the release's failed jobs: that runs the gate again and the jobs after it.
Pushes to `main` share one CI queue, so a newer push replaces an older one's queued run, which ends cancelled and
fails the gate. Tag the newest commit on `main`, or one whose `Full CI` passed; to release a replaced commit, rerun its
run first (`gh run rerun <run id>`).
`vX.Y.Z` is a release and `vX.Y.Z-rcN` a candidate, which goes
to the appcast's `beta` channel and not to the stable download. `Scripts/release/release_notes.py` writes the notes from
the `feat`, `fix` and `perf` commits since the tag before; with no tag before, the notes are
`Scripts/release/first-release.md`. When the commit titles say something other than what shipped, put the notes in the
body of the annotated tag's message instead (`git tag -a vX.Y.Z --cleanup=whitespace -F <file>`, the subject line first):
that body is then the notes as written. A manual run of the workflow is a dry run with ad hoc signing
and a throwaway key, and publishes nothing. Its gate checks the run's own commit, or the commit whose full SHA the
`gate_commit` input names (`gh workflow run release.yml --ref <branch> -f gate_commit=<sha>`). After the disk image is stapled, `verify-image.sh` runs `codesign` on the app inside it, and `spctl` in a tag
run. A pull request runs no release workflow: `Build and test`, the one macOS job, archives Release ad hoc and runs
`Scripts/release/verify-app.sh adhoc` on it for every push to `main` that builds and for a pull request that changes what
the release reads or signs, as `Scripts/ci-changes.sh` decides. A pull request that leaves `release` false is built in Debug only.
`Scripts/check-build.sh` holds the Debug build to what a build from a clone carries; the archive is held to
`verify-app.sh` instead, because it carries a feed address and a key on purpose. Both check that the app claims its two URL
schemes. `check-build.sh` also checks that a Debug build has a bundle identifier of its own, and `verify-app.sh` that the
archive is `Marfa Browser.app` with the release's bundle identifier and display name. Before tagging, check that
`live.yml`'s last run is green, or run it.

The `release` environment has no required reviewer, because agents release. Its one rule is a deployment rule that
admits only `v*` tags. The `Release tags` ruleset limits who can create, move or delete a `v*` tag: the environment
admits any such tag, and a tag's own workflow decides what runs. That ruleset and the gate are the protection. The
`gh api` commands for the rule and the ruleset are in the
[template's README](https://github.com/withmarfa/marfa-swift-app-template#release), whose environment command also adds
a reviewer: leave that out here. The environment holds these secrets:
`APPLE_DEVELOPER_ID_P12`, `APPLE_DEVELOPER_ID_P12_PASSWORD`, `APPLE_NOTARY_KEY`, `APPLE_NOTARY_KEY_ID`,
`APPLE_NOTARY_ISSUER_ID`, `APPLE_TEAM_ID`, `SPARKLE_ED_PRIVATE_KEY`, `SPARKLE_ED_PUBLIC_KEY`, `DOWNLOADS_URL`,
`R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_S3_ENDPOINT` and `R2_BUCKET`. The keychain access group and the profile
that allows it are identifiers, not secrets, so they are repository variables: `KEYCHAIN_ACCESS_GROUP` (the team
identifier, a dot and the bundle identifier) and `PROVISIONING_PROFILE_ID` (the App Store Connect identifier of the
Developer ID profile). The workflow fetches that profile with the notary key. `build` signs the disk image with the
Sparkle key, and `publish` signs the appcast with it. Never print a secret's value.

## Code Review Rules

Hold every change to these. A violation is a defect, not a preference.

- A change loses a person's text: a text field that does not register with `UnsavedText`, a save that discards its text on
  failure, a quit or sign-out that does not flush first, or a close that does not save its fields as they go and tell
  the person at once of text that could not be saved.
- A change rewrites an item's Markdown bytes it was not asked to edit, such as by normalizing, trimming or re-encoding.
- A change reads a whole list, or counts or filters in memory what the package can ask for a page at a time.
- A change adds a singleton (`static let shared`), a global store, a sync driver of its own (`drain(`, `hydrate(`) or a
  second path to the server (`URLSession` outside `MarfaConnection`): `lint.sh` flags each. Pass an instance in from
  `AppRoot`; use `CopyKeeping`.
- A package depends on the app or on another feature package (flagged), or an area edits another area's file.
- A Debug build reaches the login keychain, an updater or a provisioning profile.
- The app target stays thin: logic that a test could run belongs in a package, with a test.
- No `#available`, force unwrap, warning, Swift 5 mode or relaxed concurrency setting, and no `try!` in `App/` or
  `Sources/`. Every target and test target lists Swift 6 and the three upcoming features. `lint.sh` flags `#available`,
  `try!` and a missing setting.
- Every dependency is pinned exactly, in every place that names it, and `Scripts/check-pins.sh` passes.
- The sign-in asks for more access than the owner's, or the app claims a URL scheme other than its bundle identifier and
  `marfa`.
- No secret, key, team identifier or keychain access group is committed. `Config/Local.xcconfig` stays ignored.
- Code lifted from Marfa for Mac without a note in the pull request saying what it lifted, or lifted without being
  rewritten, or one of the parts that must never be lifted.
- A new view invents a look instead of using plain system controls or the agreed design.
- A view writes a color, a number that a token covers or words into itself instead of taking them from `BrowserDesign`
  (or, for words, from its own package's `Words`), or draws by hand a control the system has.
- A release script prints names, never values, and the upload puts the appcast last (`test_release.py` checks the order).
- An action is not pinned by commit SHA, or a workflow other than `pr-description.yml` runs on an edited description
  (`check-workflows.sh` flags both).
- A guidance file is over Codex's 32,768 bytes. `lint.sh` holds the root `AGENTS.md` at 57,344 until it is cut.
- An instruction in this file or the README that the change makes stale, or a change to behavior a reader would notice
  that is not raised as an issue on withmarfa/docs in the same work. The README holds no feature list: Marfa's docs
  describe what the app does.
