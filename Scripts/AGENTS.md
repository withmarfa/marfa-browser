# Scripts

The root `AGENTS.md` still governs. Each script says what it does and takes at its top.

## Building against an unreleased marfa-swift

- **`Scripts/local-marfa-swift <marfa-swift checkout>` builds this worktree against that checkout.** The checkout first
  needs `Frameworks/MarfaCoreFFI.xcframework`, which its `scripts/core.sh` makes; add
  `MARFA_CORE_LOCAL=<marfa checkout>` for a core that is not released either.
- **Only a build through the workspace sees the override.** `swift test --package-path` still uses the pinned release.
- **Run `Scripts/local-marfa-swift --undo` before you push.** `Scripts/check-pins.sh` fails until you do, and the pull
  request pins a released marfa-swift.

## Measuring the app

- **Run `Scripts/measure-app.py <path to a Debug build>` before a release that touches lists or the start.** It fails
  when Home takes more than 1 second to draw its first row, or when the app uses 2% of a core or more while nothing
  changes. `MARFA_API_URL` and `MARFA_API_KEY` name a throwaway Marfa. It opens the app's window behind the others.

## Tests that fail only in CI

- **Run a package's built tests on the efficiency cores with other work beside them.** It finds in minutes what GitHub's
  Mac runner finds. Start a few `taskpolicy -b yes >/dev/null &`, then run
  `taskpolicy -b swift test --skip-build --disable-keychain --package-path Packages/BrowserCore`. Stop each `yes` by its
  own PID, never by name.

## Live tests

- **Use a disposable Marfa, never a person's.** The tests need a key with every owner permission, and some delete items
  for good.
- **They skip unless `MARFA_API_URL` and `MARFA_API_KEY` name a Marfa.** The ones that write or delete also need
  `MARFA_LIVE_DELETES` equal to `MARFA_API_URL`. `LiveScreens` also needs `BROWSER_LIVE_RENDER_DIR`, and only reads.
- **`Scripts/live-tests.sh` boots a throwaway Marfa and runs them all.** `live.yml` runs it weekly and on demand.
- **`xcodebuild` passes a variable to the tests only with the `TEST_RUNNER_` prefix;** `swift test` passes the plain
  name.
