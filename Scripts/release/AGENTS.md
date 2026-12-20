# Releasing

How a release is made, gated and withdrawn. The root `AGENTS.md` still governs. Read this file before you tag, change
`release.yml` or a script in this folder, or withdraw a release.

## The gate

- **A `v*` tag runs `release.yml`. The tag must be on `main`, and a tag publishes only once its commit's `Full CI` has
  passed.** The first job, `gate` (`full_ci.py`), reads only the newest `ci.yml` run that a push to `main` started for
  the commit, never a pull request's. It waits while that run is not started, queued or running (every minute, up to
  100 minutes), then passes only if its latest attempt's `Full CI` succeeded.
- **`gate` holds no environment and no secret,** and every other job needs it, except in a withdraw run, which builds
  nothing.
- **If the gate refuses a tag whose `Full CI` later passes,** rerun the release's failed jobs. Pushes to `main` share
  one CI queue: a newer push cancels a queued older run, which then fails the gate. Tag the newest commit on `main` or
  one whose `Full CI` passed, or rerun the replaced run first (`gh run rerun <run id>`).
- **Before tagging, check that `live.yml`'s last run is green,** or run it.

## Versions and notes

- `vX.Y.Z` is a release; `vX.Y.Z-rcN` is a candidate, which goes to the appcast's `beta` channel, not the stable
  download. The version and build number come from the tag (`version.py`); `MARKETING_VERSION` stays `0.0.0`.
- `release_notes.py` writes the notes from the `feat`, `fix` and `perf` commits since the tag before (or
  `first-release.md`). When the titles say something other than what shipped, write the notes in the annotated tag's
  body (`git tag -a vX.Y.Z --cleanup=whitespace -F <file>`, subject line first).
- A manual run without `withdraw` is a dry run (ad hoc signing, a throwaway key, nothing published). Its gate checks the
  run's commit or the one `gate_commit` names
  (`gh workflow run release.yml --ref <branch> -f gate_commit=<sha>`).

## What checks the build

- A pull request runs no release workflow. `Build and test` archives Release ad hoc and runs `verify-app.sh adhoc`, the
  release scripts' macOS tests and the warnings check on the archive only for a push to `main` or a pull request that
  changes what a Release build alone can break (`Scripts/ci-changes.sh`): the workflows, `Scripts/release/`,
  `Scripts/configure`, `Config/`, `App/Info.plist`, `App/Entitlements/`, `AppleBridgeHelper/`, the Xcode project and workspace,
  `Packages/Updates/`, any `Package.swift` or `Package.resolved`, and a Swift file with code only one configuration
  compiles (`#if !DEBUG`, or `#if DEBUG` with an `#else`). Any other change builds Debug only, about 24 minutes less.
- **Every tag's release run holds the build to the same checks, before it exports, notarizes or uploads anything:** the
  archive's compiler warnings (`check-build-warnings.sh`), `test_release.py`, `verify-app.sh` and `verify-image.sh`.
  A Release-only break that no rule in `ci-changes.sh` predicts, such as a Release build that cannot see a symbol that
  only a `#if DEBUG` block declares in another file, fails that run and publishes nothing. Fix it forward, and tag again
  with a higher version. When a change adds a check to the CI archive, add it to `release.yml` as well.
- `Scripts/check-build.sh` holds the Debug build to what a build from a clone carries. The archive is held to
  `verify-app.sh` instead, because it carries a feed address and a key on purpose. Both check that the app claims its
  two URL schemes. `check-build.sh` also checks that a Debug build has a bundle identifier of its own, and
  `verify-app.sh` that the archive is `Marfa Browser.app` with the release's bundle identifier and display name, and
  carries the Apple bridge's helper (`Contents/Helpers/Marfa Apple Bridge.app`) with the bridge's identifier and the
  apple-bridge version (`APPLE_BRIDGE_BUNDLE_IDENTIFIER` and `APPLE_BRIDGE_VERSION` in `Config/Base.xcconfig`), the
  same signature, no profile and exactly its two entitlements. `check-build.sh` checks that a Debug build's helper has
  the bridge's identifier with `.debug`.
- After stapling, `verify-image.sh` runs `codesign` on the app inside the disk image, and `spctl` in a tag run.
- A release script prints names, never values, and the upload puts the appcast last (`test_release.py` checks the
  order).

## Withdrawing

**Sparkle never downgrades:** withdraw a bad release, then fix it with a higher version.
`gh workflow run release.yml --ref <newest release tag> -f withdraw=<tag>` takes the tag out of the appcast, moves a
release's stable download to the newest release left (checked against its enclosure's length, address and signature),
marks the GitHub release a withdrawn pre-release, and signs and uploads the appcast last. It needs a release tag's ref,
for the `release` environment, and stops first when that tag's commit is not on `main`. `publish` refuses a tag whose
GitHub release is marked withdrawn, so keep that release: deleting it lets a rerun of its tag publish it again. Never rerun a release run of v0.1.8 or earlier: it uploads an
unsigned appcast, which every copy refuses.

`publish` and `withdraw` sign the appcast with the Sparkle key and stop before they publish anything if the signature
does not verify, because the app requires a signed feed (`SURequireSignedFeed`).

## The release environment

- **It has no required reviewer, because agents release.** Its one rule is a deployment rule that admits only `v*`
  tags. The `Release tags` ruleset limits who can create, move or delete a `v*` tag. That ruleset and the gate are the
  protection. The `gh api` commands for the rule and the ruleset are in the
  [template's README](https://github.com/withmarfa/marfa-swift-app-template#release), whose environment command also
  adds a reviewer: leave that out here.
- **Its secrets** are listed in `release.yml` where each job uses them. The keychain access group and the provisioning
  profile that allows it are identifiers, not secrets, so they are repository variables: `KEYCHAIN_ACCESS_GROUP` (the
  team identifier, a dot and the bundle identifier) and `PROVISIONING_PROFILE_ID`. Never print a secret's value.
- **The keychain access group** is empty by default, and the app then keeps its sign-in in the user's default keychain.
  A Release build gets the group from the repository variable, which gives it the `keychain-access-groups`
  entitlement, so a build with a group cannot be ad hoc signed. `ENTITLEMENTS_NAME` picks `Plain` or
  `KeychainAccessGroup` in `App/Entitlements/`, because an xcconfig cannot make one entitlement conditional.
