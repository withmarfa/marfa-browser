# Marfa Browser

Marfa Browser is a Mac app for browsing, reading, editing and looking after one person's [Marfa](https://marfa.so). It
is built only on the [marfa-swift](https://github.com/withmarfa/marfa-swift) package: the package owns the connection,
the local copy, sync and the queue of writes, and the app shows them and lets a person act on them.

Before you change an area, open its nested file. A tool that starts at the root does not load it.

| Before you change | Read |
| --- | --- |
| The editor, its page or how a save behaves | `Packages/ItemEditor/AGENTS.md` |
| A text field, a window close, a sheet or a quit; a type in `BrowserCore` | `Packages/BrowserCore/AGENTS.md` |
| Signing in, setting up a Marfa, This Mac or the Apple bridge | `Packages/Setup/AGENTS.md` |
| A screen, token, part, word or render test | `Packages/BrowserDesign/AGENTS.md` |
| Lists, the palette, deletes, sheets, commands or an item's window | `Packages/BrowserShell/AGENTS.md` |
| Tagging, releasing or a release workflow | `Scripts/release/AGENTS.md` |
| Live tests, a test that fails only in CI, measuring the app, or building against an unreleased marfa-swift | `Scripts/AGENTS.md` |

## Build and test

Build with no signing and no `Local.xcconfig`, as CI does. This builds the app and runs every package's tests:

```sh
Scripts/lint.sh
xcodebuild test -workspace MarfaBrowser.xcworkspace -scheme 'MarfaBrowser Tests' -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath path/to/derived -disableAutomaticPackageResolution CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
Scripts/check-build.sh "path/to/derived/Build/Products/Debug/Marfa Browser.app"
Scripts/check-dead-code.sh path/to/derived
```

Run one package, or one suite of it, with:

```sh
swift test --disable-keychain --package-path Packages/BrowserCore --filter QuitDecisionTests
```

- **Every `swift build`, `swift test` and `swift package` call takes `--disable-keychain`.** Without it, SwiftPM reads
  the login keychain and raises a dialog on the Mac's screen.
- **Do not launch the app from an agent session:** it opens a window.
- **The dead code check sees only what a Debug build compiles.** Mark a declaration that only a Release build uses with
  `// periphery:ignore - <why>`. A `public` declaration that only tests use counts as dead: make it `internal`.

## Layout and ownership

Each area is one local Swift package under `Packages/`, so work on two areas never changes the same file.

- **The app target (`App/`) only connects the packages.** `AppRoot` makes the connection and gives each package what it
  needs. Keep it thin.
- **A package never depends on the app or on another feature package.** Put the shared type in `BrowserCore` and let
  `AppRoot` connect the two. The few allowed exceptions are in `Scripts/check-rules.sh`.
- **`BrowserCore` does no networking, and `BrowserDesign` depends on nothing.** Only `MarfaConnection` reaches the
  server.
- **`TestSupport` and `LiveScreens` are for tests only.** No product target uses them.
- **`OwnerPages` is Your Marfa,** the pages for looking after the owner's Marfa; its This Mac page is in `Setup`.

## Data rules

These protect a person's text. Every change is held to them.

- **Never drop or silently overwrite text.** A write that cannot be kept where it was meant goes where the person can
  get it back, and the person is told. A save that fails returns the text to its caller.
- **A connector secret or a password is the one exception:** the app clears it when it sends it, even if the save fails,
  and never keeps it. The person types it again.
- **An item's Markdown is held byte for byte** and is never rewritten unless the person edits it. Do not normalize line
  endings, trim whitespace, change the Unicode form or re-serialize the text on read, display, copy or save.
- **Every text field that writes Marfa data registers with `UnsavedText`** when it appears, and saves what it holds
  before it lets go. A text field that does not register loses its text on quit.
- **Lists read pages through `ItemListing`:** the IDs, and the rows on screen with a margin around them. Nothing reads a
  whole list to count it, filter it or find an item.
- **Stores and sign-ins are keyed by instance ID, with no singletons,** so the app can show more than one Marfa.
- **The package owns sync, the queue and the working copy.** Show what it reports, and never write a second path to the
  server. Every write the app queues goes through `CopyKeeping` in `MarfaConnection`.
- **Code that reads an answer from the queue writes with `writeKeepingAnswer` and ends with `stopKeepingAnswers`.**
  Otherwise the driver clears the answer before it is read.
- **A trash, a purge and a view's create or delete are direct calls to the server,** so they fail offline.
- **The sign-in asks for the owner's access** (`Authorization.Client.owner`) and no more.

## Rules for the code

- **macOS 27 only, Apple silicon only.** Write no `#available` or `@available` for an older release.
- **Swift 6 with complete strict concurrency, and warnings are errors.** The app's default isolation is the main actor;
  a package has none, so mark what needs the main actor or `Sendable`. Mark work that must leave its caller's actor
  `@concurrent`.
- **Every package target sets** `.swiftLanguageMode(.v6)` and the upcoming features `NonisolatedNonsendingByDefault`,
  `InferIsolatedConformances` and `MemberImportVisibility`, to match the app's settings in `Config/Base.xcconfig`.
- **A Debug build never touches the login keychain and never updates itself.** It signs in through the browser into
  `Keychain.memory`, or with `MARFA_API_URL` and `MARFA_API_KEY` from a personal copy of the scheme with **Shared**
  cleared, so the key stays out of Git. `Config/Debug.xcconfig` empties the keychain access group and the update
  settings after `Local.xcconfig`; keep that order.
- **A Debug build never touches the person's own installed programs.** It installs Marfa only where
  `MARFA_INSTALL_TEST_ROOT`, `MARFA_INSTALL_TEST_NAME` and `MARFA_INSTALL_TEST_PORT` say, and the connector host only in
  `MARFA_INSTALL_TEST_HOME`, where it also runs the Apple bridge.
- **A Debug build is a separate app to macOS,** with its own bundle identifier, name, settings, local copies and URL
  scheme. Read the bundle identifier or display name from `Bundle.main`, never a literal.
- **The bundle is `Marfa Browser.app` in both configurations,** so quote every path to it.
- **Dependencies are pinned exactly, everywhere they are named:** marfa-swift, apple-bridge and Sparkle.

## Design

- **Take structure from the agreed designs.** For anything not yet designed, use plain system controls. Do not invent a
  look, a color, an icon or a layout.
- **Words people read follow the Writing section of Apple's Human Interface Guidelines.**
- **Do not carry over from Marfa for Mac,** the archived `withmarfa/marfa-mac`, its whole-library engine, settings sync,
  sign-in to two Marfas or extra layouts. A pull request that lifts other code from it rewrites the code to this file's
  rules and says what it lifted. The Library here is a tier of items, never a name for a connected Marfa.

## How to add

- **A screen from another package:** give `PaneProviders` a closure that builds the view, and fill it in `AppRoot`. A
  section of Your Marfa is also a static `YourMarfaSection`, listed in `OwnerPages.places`; the palette and the Marfa
  mark lead only to listed sections.
- **A command:** declare a `BrowserCommand`, list it in your package's `commands` array, and add a new array to the
  `CommandCatalog` in `AppRoot`.
- **A word:** add it to the package's `Localizable.xcstrings` and `Words` together.

## Tests

- **Compare text byte for byte with `sameBytes`** (a test target's `ByteText.swift`), never `String ==`, which counts a
  composed and a decomposed "é" as equal.
- **Wait in a test with `TestSupport`'s `eventually`, `reach` or `settle`,** never a fixed delay. Take scratch settings
  from `ScratchDefaults.make(_:)`, never `UserDefaults.standard`.
- **Send a test's key presses to `TestSupport`'s `KeyWindow`,** which plays no alert sound and fails the test when
  nothing takes a key it did not expect to go untaken.
- **Put a time limit through `expectWithinSpeedLimit`,** which holds only when `BROWSER_SPEED_LIMITS` is set; CI never
  sets it.
- **Tests build from the workspace's `MarfaBrowser Tests` scheme;** run and archive the project's `MarfaBrowser` scheme.
  Add a new package or test target to the workspace and to that test scheme, or CI does not run it.

## Working here

- **Read Code Review Rules, at the end of this file, before you build.** A finished change is held to them.
- **Write American English** in code, comments, commits and prose.
- **Comments say only what the code cannot.** Public documentation follows the Google developer documentation style
  guide.
- **Commit no personal details of any machine or person:** no absolute paths, hostnames, account names or credentials.

## Getting work to `main`

- **Make worktrees in `.claude/worktrees/`:** `git worktree add .claude/worktrees/<name> -b <branch> origin/main`.
- **Work reaches `main` only by a squash-merged pull request.** The title is a scoped Conventional Commit, and release
  notes are written from the `feat`, `fix` and `perf` titles, so say what a person notices.
- **Open a pull request as a draft.** The description fills `Summary`, `Changes` and `Testing`, and keeps
  `Notes for reviewers` and `Checklist`, with every box ticked honestly. A draft runs no macOS job and reports
  `Draft CI`, so `Full CI` stays expected until the pull request is ready.
- **A session merges its own pull request** once the review its risk calls for is done, with that depth stated on the
  pull request. The required checks are `Full CI` and `Pull request description`:
  `gh pr merge <n> --squash --auto --delete-branch` merges once they pass.
- **Update a branch only for a conflict or for something on `main` it needs.** A clean update of a head that already
  passed `Full CI` does not need a second run: cancel it, check that `git diff origin/main...HEAD` shows the same change
  as before, and merge with `--admin` in place of `--auto`.
- **When `main` is red, fix it first,** in one small pull request, because it fails the checks of every open one. A fix
  that changes only tests merges with `--admin` once its local quick checks pass.
- **After the merge, remove the worktree and delete its branch** with `git branch -D`, because git sees a squash-merged
  branch as unmerged. If git refuses a removal, report it rather than forcing it.
- **A run that Dependabot starts is held,** and `Full CI` stays expected. Run it with `gh pr ready --undo <n>` and then
  `gh pr ready <n>`, or push a commit; a rerun stays held, and closing the pull request makes Dependabot drop the
  update.
- **Pin every action by commit SHA.** Only `pr-description.yml` runs on an edited description.

## Releasing

- **The version is a git tag;** `MARKETING_VERSION` stays `0.0.0`.
- **Before you tag, read `Scripts/release/AGENTS.md`.** Sparkle never downgrades: withdraw a bad release, then fix it
  with a higher version.

## Code Review Rules

A violation is a defect, not a preference. A finding says how it fails: the input, state or step, and what goes wrong.

- **A change loses a person's text:** a field that does not register with `UnsavedText`, a save that discards its text
  on failure, a quit or sign-out that does not flush first, or a close that does not save and tell the person.
- **A change rewrites Markdown bytes it was not asked to edit.**
- **A change reads a whole list,** or counts or filters one in memory.
- **A change adds a singleton, a global store, a sync driver of its own or a second path to the server.**
- **A Debug build reaches the login keychain, an updater, a provisioning profile or the person's own installed
  programs.**
- **The sign-in asks for more than the owner's access,** or the app claims a URL scheme other than its bundle identifier
  and `marfa`. The build checks see that those two are claimed, not that no other is.
- **A secret, key, team identifier or keychain access group is committed,** or a release script prints a value.
- **The app target holds logic a test could run.** Put it in a package.
- **A package depends on the app or on another feature package,** or an area edits another's file.
- **A view invents a look,** writes a color, a covered number or words into itself, or draws a control the system has.
- **A guidance file or the README goes stale,** or a change a reader of the docs would notice is not added, in the same
  work, to the docs issue that covers it: withmarfa/docs#1434 (finding and reading), #1447 (making and editing), #1477
  (setting up), #1570 (looking after a Marfa) or #1469 (settings). It gets no issue of its own until the app has pages.

CI also fails, and says what to do, on a disallowed dependency, `#available`, `try!`, a force unwrap, a warning, a
target without the Swift settings in Rules for the code, dead code, an inexact pin, an unpinned action and a guidance
file over its size.
