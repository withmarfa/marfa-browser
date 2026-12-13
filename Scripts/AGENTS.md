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
