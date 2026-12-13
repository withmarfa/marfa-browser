# AGENTS.md

Marfa Browser is a Mac app for browsing, reading, editing and looking after one person's [Marfa](https://marfa.so). It is
built only on the [marfa-swift](https://github.com/withmarfa/marfa-swift) package: the package owns the connection,
the local copy, sync and the queue of writes, and the app shows them and lets a person act on them. It is built for
macOS 27 on Apple silicon, signed with a Developer ID and updated by Sparkle.

The app is in early development. Read this file before you change anything, and open the nested file for an area before
you change it: a tool starting here does not load it.

| Before you change | Read |
| --- | --- |
| The editor, its page or how a save behaves | `Packages/ItemEditor/AGENTS.md` |
| A text field, a window close, a sheet or a quit; a type in `BrowserCore` | `Packages/BrowserCore/AGENTS.md` |
| Signing in, setting up a Marfa or This Mac | `Packages/Setup/AGENTS.md` |
| A screen, token, part, word or render test | `Packages/BrowserDesign/AGENTS.md` |
| Lists, the palette, deletes, sheets, commands or an item's window | `Packages/BrowserShell/AGENTS.md` |
| Tagging, releasing or a release workflow | `Scripts/release/AGENTS.md` |

## Build and test

Run builds with no signing and no `Local.xcconfig`, which is what CI and a stranger's clone do:

```sh
Scripts/lint.sh
xcodebuild test -workspace MarfaBrowser.xcworkspace -scheme 'MarfaBrowser Tests' -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath path/to/derived -disableAutomaticPackageResolution CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
Scripts/check-build.sh "path/to/derived/Build/Products/Debug/Marfa Browser.app"
```

That one command builds the app and every package's tests and runs them, as CI does. `swift test --disable-keychain
--package-path Packages/BrowserCore` (or another package) is a quick run of one package.

- **Every `swift build`, `swift test` and `swift package` call takes `--disable-keychain`.** Without it, SwiftPM reads
  credentials from the login keychain and raises a dialog on the Mac's screen. `xcodebuild` builds unsigned and never
  uses it.
- **`Scripts/check-dead-code.sh path/to/derived`** runs Periphery on the index that the `xcodebuild test` above leaves in
  its derived data path, and builds nothing. CI runs it after the tests. It sees only what a Debug build compiles: mark a
  declaration that only a Release build uses with `// periphery:ignore - <why>`.
- **Do not launch the app from an agent session:** it opens a window.
- **A test of byte-for-byte text compares UTF-8 bytes** (`sameBytes`, in each test target's `ByteText.swift`), never
  `String ==`, which counts a composed and a decomposed "é" as equal.
- **A test waits for a result with `TestSupport`'s `eventually` or `reach`** (or its `settle` for a window), never a
  fixed delay, so a wait that times out fails with a message. A test's scratch settings store is
  `ScratchDefaults.make(_:)`, which removes itself; never `UserDefaults.standard` or a store that is left behind.

### Building against an unreleased marfa-swift

`Scripts/local-marfa-swift <marfa-swift checkout>` builds this worktree against a marfa-swift change that is not
released. The checkout needs its `Frameworks/MarfaCoreFFI.xcframework`, which `scripts/core.sh` makes there (with
`MARFA_CORE_LOCAL=<marfa checkout>` for a core that is not released either). The script adds the checkout to
`MarfaBrowser.xcworkspace`, linked in as the git-ignored `.local/marfa-swift`, so the app and every package build against
it. Only a build through the workspace sees the override; `swift test --package-path` still resolves the pinned
release. It changes this worktree only. `Scripts/local-marfa-swift --undo` puts back the workspace and both
`Package.resolved` files, and `Scripts/check-pins.sh` fails until you have run it, so the override never reaches a pull
request. The pull request pins the released marfa-swift.

### Live tests

They skip unless their environment names a Marfa. **Use a disposable Marfa**: they need a key with
every owner permission, and some delete items. `Scripts/live-tests.sh` runs them against a throwaway Marfa,
and `live.yml` runs it weekly and on demand.

| Suite | Needs | Writes or deletes |
| --- | --- | --- |
| `MarfaConnection`: `LiveAccountTests`, `LiveCollectionReadingTests` | `MARFA_API_URL`, `MARFA_API_KEY` | Nothing on the Marfa |
| `MarfaConnection`: `LiveServerTests`, `LiveOrganisingTests`, `LivePropertyTests`, `LiveBinTests`, `LivePictureTests`; `OwnerPages`: `LivePluginsTests`, `LiveAccessTests`, `LiveWebhooksBackupsTests` | The same, and `MARFA_LIVE_DELETES` equal to `MARFA_API_URL` | Items, views, collections, a plugin, key and webhook made, for good; and the items `MARFA_LIVE_PARENT`, `MARFA_LIVE_CHILDREN` and `MARFA_LIVE_FILLERS` name |
| `LiveScreens` | `MARFA_API_URL`, `MARFA_API_KEY`, `BROWSER_LIVE_RENDER_DIR` | Nothing on the Marfa; pictures in the folder |

`xcodebuild` passes a variable to the tests only with the `TEST_RUNNER_` prefix; `swift test` passes the plain name.

## Code Review Rules

A violation is a defect, not a preference. Each rule's home is named, and so is what checks it.

- **A change loses a person's text:** a field that does not register with `UnsavedText`, a save that discards its text on
  failure, a quit or sign-out that does not flush first, or a close that does not save and tell the person. Home: Data
  rules and `Packages/BrowserCore/AGENTS.md`.
- **A change rewrites Markdown bytes it was not asked to edit.** Home: Data rules. Tests compare with `sameBytes`.
- **A change reads a whole list** or counts or filters one in memory. Home: Data rules.
- **A change adds a singleton, a global store, a sync driver of its own or `URLSession` outside `MarfaConnection`.**
  `check-rules.sh` flags the singleton and `URLSession`.
- **A package depends on the app or on another feature package,** or an area edits another's file. `check-rules.sh`
  flags the dependency.
- **A Debug build reaches the login keychain, an updater or a provisioning profile.** `check-build.sh` checks it.
- **The app target holds logic a test could run.** Put it in a package.
- **A change adds `#available`, `try!` (tests included), a force unwrap, a warning, Swift 5 mode or a relaxed
  concurrency setting.** `check-rules.sh` flags `#available`, `try!` and a missing setting; `check-build-warnings.sh`
  flags a warning.
- **A package holds code nothing uses,** or a `public` declaration no production code outside the package uses.
  `check-dead-code.sh` fails on a package in its `clean_packages` list and lists the findings in the others.
- **A dependency is not pinned exactly** everywhere it is named. `check-pins.sh` fails.
- **The sign-in asks for more than the owner's access,** or the app claims a URL scheme other than its bundle
  identifier and `marfa`. `check-build.sh` and `verify-app.sh` check the schemes.
- **A secret, key, team identifier or keychain access group is committed,** or a release script prints a value.
- **Code is lifted from Marfa for Mac** without a note in the pull request, or from the list that must never be lifted.
- **A view invents a look,** writes a color, a covered number or words into itself, or draws a control the system has.
  Home: `Packages/BrowserDesign/AGENTS.md`.
- **An action is not pinned by commit SHA,** or a workflow other than `pr-description.yml` runs on an edited description.
  `check-workflows.sh` flags both.
- **A guidance file is over its size limit,** or a nested `AGENTS.md` has no `CLAUDE.md` symlink. `check-rules.sh`
  flags both.
- **A guidance file or the README goes stale,** or a change a reader would notice is not raised as an issue on
  withmarfa/docs in the same work.

## Layout and ownership

The app target is the composition root. Each area is one local Swift package, so work on two areas never changes the
same file. **A package never depends on the app**, and it reaches another package only through the types in
`BrowserCore`.

| Path | What it holds |
| --- | --- |
| `App/` | The app target: `AppMain`, `AppRoot` (makes the connection and `BrowserServices`, and gives each package what it needs), `Info.plist` and `Entitlements/`. Keep it thin. |
| `Packages/BrowserCore/` | The types and protocols every package shares. It does no networking. |
| `Packages/BrowserDesign/` | The design system. It depends on nothing. |
| `Packages/MarfaConnection/` | The data layer over the package's `LiveList` and `WorkingCopy`. Its `Live*Tests` prove writes against a test Marfa. |
| `Packages/BrowserShell/` | The browser window, its lists, commands and item windows, and the panel (`Anywhere/`) over another app. |
| `Packages/ItemEditor/` | The editor for an item's title and text, and the page (`Page/`) it hosts. |
| `Packages/ItemLinks/` | `marfa://` links and where they open. |
| `Packages/AppSettings/` | The settings window. |
| `Packages/OwnerPages/` | Your Marfa: the models for looking after the owner's Marfa, its pages (`Views/`, each in `OwnerPageView`), and a placeholder for each section whose page is not built. |
| `Packages/Setup/` | The setup window, This Mac and `LocalPrograms`. |
| `Packages/LiveScreens/` | Test-only: draws the real screens offscreen from a test Marfa's data. |
| `Packages/Updates/` | The updater: Sparkle, made only for a build that carries a feed and a key. |
| `Packages/TestSupport/` | Test-only: the waits, gates, scratch settings and off-screen drawing (`OffscreenRender`) every test target shares. No product target uses it. |
| `Config/`, `Scripts/` | Build settings (`Config/Local.xcconfig` is git-ignored), and the checks, CI scripts and `release/`. |
| `MarfaBrowser.xcworkspace` | The project and every package. Its shared scheme `MarfaBrowser Tests` builds the app and runs every package's tests; run and archive the project's `MarfaBrowser` scheme. |

Dependencies are fixed in each `Package.swift`: `MarfaConnection`, `BrowserShell`, `ItemEditor`, `ItemLinks`,
`OwnerPages` and `Setup` depend on `BrowserCore`, and `AppSettings` on `BrowserCore` and `ItemLinks`. Any package that
draws a screen may also depend on `BrowserDesign`. `LiveScreens` also depends on `BrowserShell`, `ItemEditor` and
`MarfaConnection`. A test target of any package may also depend on `TestSupport`, which depends on nothing; a product
target never does. Add no other dependency between two feature packages (`check-rules.sh` checks): put the type in
`BrowserCore` and let `AppRoot` connect them.

## Data rules

These protect a person's text. Every change is held to them.

- **Never drop or silently overwrite text.** A write that cannot be kept where it was meant goes where the person can get
  it back, and the person is told. A save that fails returns the text to its caller; it never discards it. The one
  exception is a connector secret or a password: the app clears it when it sends it, even if the save fails, and never
  keeps it. The person types it again.
- **An item's Markdown is held byte for byte** and is never rewritten unless the person edits it. Do not normalize line
  endings, trim whitespace, change the Unicode form or re-serialize the text on read, display, copy or save.
- **Every text field that writes Marfa data registers with `UnsavedText`** when it appears, and saves what it holds
  before it lets go. A text field that does not register loses its text on quit. Before you add a text field, change a
  window close or a quit, read `Packages/BrowserCore/AGENTS.md`; for the editor, `Packages/ItemEditor/AGENTS.md`.
- **Lists read pages through `ItemListing`.** A list holds the IDs and reads the rows on screen and a margin around them.
  Nothing reads a whole list to count it, filter it or find an item.
- **Stores and sign-ins are keyed by instance ID, with no singletons,** so the app can show more than one Marfa.
- **The app has no sync driver of its own.** The package owns sync, the queue and the working copy. Show what the package
  reports, and never write a second path to the server. Every write the app queues goes through `CopyKeeping` in
  `MarfaConnection`. Code that reads an answer from the queue writes with `writeKeepingAnswer` and ends with
  `stopKeepingAnswers`. A trash, a purge and a view's create or delete are the copy's own calls to the server, so they
  fail offline.
- **The sign-in asks for the owner's access** (`Authorization.Client.owner`) and no more.

## Rules for the code

- **macOS 27 only, Apple silicon only.** Write no `#available` or `@available` for an older release.
- **Swift 6 with complete strict concurrency, and warnings are errors** in the app and every package. The app's default
  isolation is the main actor; a package has none, so mark what needs the main actor or `Sendable`. Every target and
  test target lists `.swiftLanguageMode(.v6)` and `.enableUpcomingFeature(_:)` for `NonisolatedNonsendingByDefault`,
  `InferIsolatedConformances` and `MemberImportVisibility`, which the app sets in `Config/Base.xcconfig`. Mark work that
  must leave its caller's actor `@concurrent`.
- **A Debug build never touches the login keychain and never updates itself.** It signs in through the browser into
  `Keychain.memory`, or with `MARFA_API_URL` and `MARFA_API_KEY` from a personal copy of the scheme (not Shared, so the
  key stays out of Git). It installs Marfa only where `MARFA_INSTALL_TEST_ROOT`, `MARFA_INSTALL_TEST_NAME` and
  `MARFA_INSTALL_TEST_PORT` say, never in the person's own. `Config/Debug.xcconfig` empties the keychain access group
  and the update settings after `Local.xcconfig`.
- **A Debug build is a separate app to macOS:** bundle identifier `com.withmarfa.browser.debug`, shown as "Marfa
  Browser Debug", with its own settings, local copies, URL scheme and log subsystem. Read the bundle identifier or
  display name from `Bundle.main`, never a literal. The bundle is `Marfa Browser.app` in both configurations, so quote
  every path to it.
- **The version is a git tag** (`Scripts/release/version.py`); `MARKETING_VERSION` stays `0.0.0`.
- **Dependencies are pinned exactly:** `marfa-swift` everywhere it is used, and Sparkle in `Packages/Updates`.
- **Comments say only what the code cannot.** Public documentation follows the Google developer documentation style
  guide, in American English.

## Design

Take structure from the agreed designs. For anything not yet designed, use plain system controls. Do not invent a look,
a color, an icon or a layout. A screen takes its colors, sizes and words from `BrowserDesign` (and a package's own
`Words`), and a part with no system equivalent is built there, once. Words people read follow the Writing section of
Apple's Human Interface Guidelines. The details are in `Packages/BrowserDesign/AGENTS.md`.

## How to add

- **A screen from another package:** add the protocol to `BrowserCore`, give `PaneProviders` a closure that builds the
  view, and fill it in `AppRoot`. A section of Your Marfa is also a static `YourMarfaSection` listed in
  `PaneProviders.yourMarfaPlaces`.
- **A command:** declare a `BrowserCommand`, list it in your package's `commands` array, and add the array to the
  `CommandCatalog` in `AppRoot`. Its `menu` is a `MenuName` (`.file`, `.edit`, `.view`, `.go`, `.window` or `.none`).
- **A text field that writes Marfa data:** register it with `UnsavedText`.
- **A word:** add it to the package's `Localizable.xcstrings` and `Words` together; the package's `WordsTests` fails
  when they differ.
- **A render test:** set the package's `*_RENDER_DIR`, draw with `TestSupport`'s `OffscreenRender` at each of its text sizes,
  and add it to the table in `Packages/BrowserDesign/AGENTS.md`.
- **A package or test target:** add it to the workspace and the `MarfaBrowser Tests` scheme.

## CI, pull requests and releasing

- **`ci.yml`** runs `Classify changes`, three Linux lint jobs and one macOS job, `Build and test`, which builds once and
  runs every package's tests. The required checks are `Full CI` (`Draft CI` on a draft) and `Pull request description`:
  `Summary`, `Changes` and `Testing` filled, then `Notes for reviewers` and `Checklist` (`check-pr-description.sh`). A
  run Dependabot starts is held, so `Full CI` stays expected.
- **A `v*` tag publishes only once its commit's `Full CI` has passed.** Sparkle never downgrades: withdraw a bad
  release, then fix it with a higher version. Read `Scripts/release/AGENTS.md` first.

## Lifting from Marfa for Mac

`withmarfa/marfa-mac` is an archived Mac app for Marfa. You may read it, and lift code only by rewriting it to this
standard. **Each pull request that lifts code says what it lifted and why the result meets this file.** Never lift its
whole-library engine, settings sync, sign-in to two Marfas or extra layouts, or its "library" as a connected Marfa
(here, the Library is a tier of items).
