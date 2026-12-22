# Releasing

How a release is made, gated and withdrawn. The root `AGENTS.md` still governs.

## Tagging

- **Check that `live.yml`'s last run is green before you tag,** or run it.
- **Push a `v*` tag on a commit of `main`.** `vX.Y.Z` is a release. `vX.Y.Z-rcN` is a candidate, which goes to the
  appcast's `beta` channel and not to the stable download. The version and build number come from the tag.
- **A tag publishes only once its commit's `Full CI` has passed** in the run that its push to `main` started; the `gate`
  job waits for it. A newer push to `main` cancels a queued older run, which then fails the gate. Tag the newest commit
  or one whose `Full CI` passed, or rerun the replaced run first (`gh run rerun <run id>`).
- **If the gate refuses a tag whose `Full CI` later passes,** rerun the release's failed jobs.
- **Notes come from the `feat`, `fix` and `perf` titles since the last tag.** When the titles say something other than
  what shipped, write the notes in the annotated tag's body, subject line first:
  `git tag -a vX.Y.Z --cleanup=whitespace -F <file>`. Git's default cleanup drops the `#` headings.
- **A manual run without `withdraw` is a dry run** that publishes nothing:
  `gh workflow run release.yml --ref <branch> -f gate_commit=<sha>`. `gate_commit` names a commit of `main` whose
  `Full CI` passed, because the gate refuses a branch's own commit.

## What checks the build

- **CI archives Release only for a change that `Scripts/ci-changes.sh` says can break it.** A Release-only break that it
  does not predict, such as a symbol only a `#if DEBUG` block declares in another file, fails the tag's run and
  publishes nothing. Fix it forward, and tag again with a higher version.
- **A check added to the archive in `ci.yml` goes in `release.yml` too.** A tag's run holds the build to the same checks
  before it exports, notarizes or uploads anything.
- **`check-build.sh` is for a Debug build and `verify-app.sh` for the archive,** which carries a feed address and a key
  on purpose.
- **A release script prints names, never values.**
- **The upload puts the appcast last,** so the feed never names a file that is not there yet.
- **The app requires a signed feed** (`SURequireSignedFeed`), so `publish` and `withdraw` stop before they publish
  anything if the appcast's signature does not verify.

## Withdrawing

**Sparkle never downgrades:** withdraw a bad release, then fix it with a higher version.

```sh
gh workflow run release.yml --ref <newest release tag> -f withdraw=<tag>
```

- **It needs a release tag's ref,** because the `release` environment admits only those, and that tag's commit must be
  on `main`.
- **It takes the tag out of the appcast,** moves the stable download to the newest release left, and marks the GitHub
  release withdrawn.
- **Keep the withdrawn GitHub release.** `publish` refuses a tag whose release is marked withdrawn, so deleting it lets
  a rerun of the tag publish it again.
- **Never rerun a release run of v0.1.8 or earlier.** It uploads an unsigned appcast, which every copy refuses.

## The release environment

- **It has no required reviewer, because agents release.** What protects it is its rule that admits only `v*` tags, the
  `Release tags` ruleset, which limits who can create, move or delete one, and `gate`. The commands that set them up are
  in the [template's README](https://github.com/withmarfa/marfa-swift-app-template#release); leave out the reviewer its
  environment command adds.
- **`gate` holds no environment and no secret,** and nothing that holds one runs before it, except a withdraw, which
  builds nothing.
- **Secrets stay in the environment.** `KEYCHAIN_ACCESS_GROUP` and `PROVISIONING_PROFILE_ID` are identifiers, so they
  are repository variables.
- **Without a keychain access group, the app keeps its sign-in in the user's default keychain.** A build with a group
  cannot be ad hoc signed. `ENTITLEMENTS_NAME` picks the entitlements file, because an xcconfig cannot make one
  entitlement conditional.
