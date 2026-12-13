# AGENTS.md

## Building against an unreleased marfa-swift

`Scripts/local-marfa-swift <marfa-swift checkout>` builds this worktree against a marfa-swift change that is not
released. The checkout needs its `Frameworks/MarfaCoreFFI.xcframework`, which `scripts/core.sh` makes there (with
`MARFA_CORE_LOCAL=<marfa checkout>` for a core that is not released either). The script adds the checkout to
`MarfaBrowser.xcworkspace`, linked in as the git-ignored `.local/marfa-swift`, so the app and every package build against
it. Only a build through the workspace sees the override; `swift test --package-path` still resolves the pinned
release. It changes this worktree only.

`Scripts/local-marfa-swift --undo` puts back the workspace and both `Package.resolved` files, and `Scripts/check-pins.sh`
fails until you have run it, so the override never reaches a pull request. The pull request pins the released
marfa-swift.

## Live tests

They skip unless their environment names a Marfa. **Use a disposable Marfa**: they need a key with
every owner permission, and some delete items. `Scripts/live-tests.sh` runs them against a throwaway Marfa,
and `live.yml` runs it weekly and on demand.

| Suite | Needs | Writes or deletes |
| --- | --- | --- |
| `MarfaConnection`: `LiveAccountTests`, `LiveCollectionReadingTests` | `MARFA_API_URL`, `MARFA_API_KEY` | Nothing on the Marfa |
| `MarfaConnection`: `LiveServerTests`, `LiveOrganisingTests`, `LivePropertyTests`, `LiveBinTests`, `LivePictureTests`; `OwnerPages`: `LivePluginsTests`, `LiveAccessTests`, `LiveWebhooksBackupsTests` | The same, and `MARFA_LIVE_DELETES` equal to `MARFA_API_URL` | Items, views, collections, a plugin, key and webhook made, for good; and the items `MARFA_LIVE_PARENT`, `MARFA_LIVE_CHILDREN` and `MARFA_LIVE_FILLERS` name |
| `LiveScreens` | `MARFA_API_URL`, `MARFA_API_KEY`, `BROWSER_LIVE_RENDER_DIR` | Nothing on the Marfa; pictures in the folder |

`xcodebuild` passes a variable to the tests only with the `TEST_RUNNER_` prefix; `swift test` passes the plain name.
