#!/usr/bin/env bash
# The workflow expressions below are matched literally.
# shellcheck disable=SC2016
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
classifier="${root}/Scripts/ci-changes.sh"
failed=0

check() {
  if [[ "$2" == "$3" ]]; then
    echo "ok: $1"
  else
    echo "FAIL: $1: expected $3, got $2"
    failed=1
  fi
}

runs() {
  local what="$1" want="$2"
  shift 2
  if (($# == 0)); then
    check "${what}" "$(: | "${classifier}" -)" "${want}"
  else
    check "${what}" "$(printf '%s\0' "$@" | "${classifier}" -)" "${want}"
  fi
}

runs "the README" false README.md
runs "documentation and the licence" false AGENTS.md LICENSE
runs "a README in a subfolder" false Packages/Updates/README.md
runs "a pull request template" false .github/PULL_REQUEST_TEMPLATE.md
runs "Dependabot's settings" false .github/dependabot.yml
runs "an issue template" false .github/ISSUE_TEMPLATE/bug.yml
runs "agent settings" false .claude/settings.json
runs "Codex's settings" false .codex/config.toml
runs "a Git hook" false .githooks/pre-push
runs "a fixture under agent files, which a test could read" true .claude/skills/x/fixtures/input.json
runs "a workflow" true .github/workflows/ci.yml
runs "the release workflow" true .github/workflows/release.yml
runs "the description check's workflow, which its test reads" true .github/workflows/pr-description.yml
runs "the classifier" true Scripts/ci-changes.sh
runs "a release script" true Scripts/release/archive.sh
runs "a release test fixture" true Scripts/release/fixtures/feed-existing.xml
runs "an app source" true App/AppRoot.swift
runs "a package source" true Packages/Updates/Sources/Updates/AppUpdater.swift
runs "a build setting" true Config/Base.xcconfig
runs "the project" true MarfaBrowser.xcodeproj/project.pbxproj
runs "an entitlements file" true App/Entitlements/Plain.entitlements
runs "a path no rule names" true Tools/new.swift
runs "documentation beside Swift" true README.md App/AppRoot.swift
runs "an empty change" true

releases() {
  local what="$1" want="$2"
  shift 2
  if (($# == 0)); then
    check "${what}" "$(: | "${classifier}" - release)" "${want}"
  else
    check "${what}" "$(printf '%s\0' "$@" | "${classifier}" - release)" "${want}"
  fi
}

releases "the release workflow starts the release check" true .github/workflows/release.yml
releases "the CI workflow, which runs the release check, starts it" true .github/workflows/ci.yml
releases "a release script" true Scripts/release/verify-app.sh
releases "a release fixture" true Scripts/release/fixtures/feed-existing.xml
releases "a build setting" true Config/Base.xcconfig
releases "the app's Info.plist" true App/Info.plist
releases "an app source with no release-only code leaves the release check out" false App/AppMain.swift
releases "a package's Package.swift starts it" true Packages/BrowserCore/Package.swift
releases "the configure script starts it" true Scripts/configure
releases "an entitlements file starts it" true App/Entitlements/KeychainAccessGroup.entitlements
releases "the Apple bridge helper starts it" true AppleBridgeHelper/Info.plist
releases "the project file starts it" true MarfaBrowser.xcodeproj/project.pbxproj
releases "the project's shared scheme starts it" true MarfaBrowser.xcodeproj/xcshareddata/xcschemes/MarfaBrowser.xcscheme
releases "the updater package starts it" true Packages/Updates/Sources/Updates/AppUpdater.swift
releases "the project's Package.resolved starts it" true MarfaBrowser.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
releases "the workspace's Package.resolved starts it" true MarfaBrowser.xcworkspace/xcshareddata/swiftpm/Package.resolved
releases "the workspace starts it" true MarfaBrowser.xcworkspace/contents.xcworkspacedata
releases "a Package.resolved at the root starts it" true Package.resolved
releases "LocalPrograms, which only the Release app calls, starts it" true Packages/Setup/Sources/Setup/LocalPrograms.swift
releases "SignInMethod, which only the Release app calls, starts it" true Packages/MarfaConnection/Sources/MarfaConnection/SignInMethod.swift
releases "DefaultLinkOffer, which only the Release app calls, starts it" true Packages/ItemLinks/Sources/ItemLinks/DefaultLinkOffer.swift
releases "another package's source leaves it out" false Packages/BrowserCore/Sources/BrowserCore/Words.swift
releases "a file that only ends like a Package.resolved leaves it out" false Packages/BrowserCore/NotPackage.resolved
releases "documentation leaves it out" false README.md
releases "a mix with one release path starts it" true README.md Scripts/release/archive.sh
releases "an empty change cannot be told from an unread one" true

# A Swift file starts the release check only when it holds code that one configuration alone compiles. The stdin mode
# reads each file on disk under CI_CHANGES_ROOT.
code="$(mktemp -d)"
trap 'rm -rf "${code}"' EXIT
mkdir -p "${code}/App"
printf 'let a = 1\n#if DEBUG\nlet b = 2\n#endif\n' >"${code}/App/DebugOnly.swift"
printf 'let a = 1\n#if !DEBUG\nlet b = 2\n#endif\n' >"${code}/App/NotDebug.swift"
printf 'let a = 1\n  #if DEBUG\nlet b = 2\n  #else\nlet b = 3\n  #endif\n' >"${code}/App/Both.swift"
printf '#if !DEBUG\n' >"${code}/App/Notes.md"
code_releases() { check "$1" "$(printf '%s\0' "$3" | CI_CHANGES_ROOT="${code}" "${classifier}" - release)" "$2"; }
code_releases "a file that only holds Debug code leaves it out" false App/DebugOnly.swift
code_releases "a file with a branch for Release only starts it" true App/NotDebug.swift
code_releases "a file with a Debug branch and an else starts it" true App/Both.swift
code_releases "a file that is not Swift leaves it out" false App/Notes.md
code_releases "a Swift file that is not on disk leaves it out" false App/Gone.swift

# The whole script on a pull request: both answers come from one diff.
scratch="$(mktemp -d)"
trap 'rm -rf "${code}" "${scratch}"' EXIT
git -C "${scratch}" init -q
git -C "${scratch}" config user.email test@example.invalid
git -C "${scratch}" config user.name test
mkdir -p "${scratch}/App" "${scratch}/Scripts/release"
echo a >"${scratch}/App/A.swift"
git -C "${scratch}" add -A
git -C "${scratch}" commit -q -m base
base="$(git -C "${scratch}" rev-parse HEAD)"

pull_request() {
  git -C "${scratch}" add -A
  git -C "${scratch}" commit -q -m change
  (
    cd "${scratch}"
    : >"${scratch}/output"
    GITHUB_EVENT_NAME=pull_request BASE="${base}" HEAD="$(git rev-parse HEAD)" GITHUB_OUTPUT="${scratch}/output" "${classifier}" >/dev/null
    paste -sd' ' "${scratch}/output"
  )
}

echo b >"${scratch}/App/A.swift"
check "a pull request that changes only app code builds but skips the release check" "$(pull_request)" "validate=true release=false"
echo c >"${scratch}/Scripts/release/verify-app.sh"
check "a pull request that changes a release script does both" "$(pull_request)" "validate=true release=true"
git -C "${scratch}" reset -q --hard "${base}"
echo docs >"${scratch}/README.md"
check "a pull request that changes only documentation does neither" "$(pull_request)" "validate=false release=false"

# A change that takes Release-only code out of a file, or deletes the file, still starts the check.
git -C "${scratch}" reset -q --hard "${base}"
printf '#if !DEBUG\nlet a = 1\n#endif\n' >"${scratch}/App/R.swift"
git -C "${scratch}" add -A
git -C "${scratch}" commit -q -m release-only
base="$(git -C "${scratch}" rev-parse HEAD)"
printf 'let a = 1\n' >"${scratch}/App/R.swift"
check "a pull request that removes Release-only code from a file does both" "$(pull_request)" "validate=true release=true"
git -C "${scratch}" reset -q --hard "${base}"
rm "${scratch}/App/R.swift"
check "a pull request that deletes a file with Release-only code does both" "$(pull_request)" "validate=true release=true"
git -C "${scratch}" reset -q --hard "${base}"

# A Swift path in the diff that neither commit yields cannot be read, so it starts the check.
unreadable() {
  (
    cd "${scratch}"
    printf 'App/Missing.swift\0' | CHANGES_ORIGIN="${base}" HEAD="${base}" "${classifier}" - release
  )
}
check "a Swift path that neither commit can be read from starts the release check" "$(unreadable)" true

# A push to main is classified as a pull request is when the commit before it had a green run, and runs everything when not.
bin="$(mktemp -d)"
rm -f "${scratch}/output"
trap 'rm -rf "${code}" "${scratch}" "${bin}"' EXIT
push() {
  git -C "${scratch}" add -A
  git -C "${scratch}" commit -q -m change
  (
    cd "${scratch}"
    : >"${bin}/output"
    PATH="${bin}:${PATH}" GITHUB_REPOSITORY=example/example GITHUB_EVENT_NAME=push BASE="${base}" HEAD="$(git rev-parse HEAD)" \
      GITHUB_OUTPUT="${bin}/output" "${classifier}" >/dev/null
    paste -sd' ' "${bin}/output"
  )
}
git -C "${scratch}" reset -q --hard "${base}"
printf '#!/usr/bin/env bash\necho 1\n' >"${bin}/gh"
chmod +x "${bin}/gh"
echo docs >"${scratch}/README.md"
check "a push after a green run that changes only documentation builds and archives nothing" "$(push)" "validate=false release=false"
git -C "${scratch}" reset -q --hard "${base}"
echo b >"${scratch}/App/A.swift"
check "a push after a green run that changes only app code skips the archive" "$(push)" "validate=true release=false"
git -C "${scratch}" reset -q --hard "${base}"
mkdir -p "${scratch}/Scripts/release"
echo c >"${scratch}/Scripts/release/verify-app.sh"
check "a push after a green run that changes a release script archives Release" "$(push)" "validate=true release=true"
git -C "${scratch}" reset -q --hard "${base}"
printf '#if !DEBUG\nlet a = 1\n#endif\n' >"${scratch}/App/A.swift"
check "a push that adds Release-only code to a Swift file archives Release" "$(push)" "validate=true release=true"
git -C "${scratch}" reset -q --hard "${base}"
printf '#!/usr/bin/env bash\necho 0\n' >"${bin}/gh"
echo b >"${scratch}/App/A.swift"
check "a push after a run that was not green runs everything" "$(push)" "validate=true release=true"

workflow="${root}/.github/workflows/ci.yml"
validate_if="$(sed -n '/^  validate:$/,/^    runs-on:/p' "${workflow}")"
check "Build and test runs when the classification failed, or says it can be affected" \
  "$(grep -cF "&& (needs.changes.result != 'success' || needs.changes.outputs.validate != 'false')" <<<"${validate_if}")" 1

check "The release tests, the ad hoc archive and its verification wait for a release path" \
  "$(grep -cF "if: \${{ needs.changes.outputs.release != 'false' }}" "${workflow}")" 3
check "A dry run is made on demand only, so the release workflow starts on no pull request" \
  "$(grep -c '^  pull_request:' "${root}/.github/workflows/release.yml" || true)" 0
check "The release workflow still starts on a tag and on demand" \
  "$(grep -cE "^  (push|workflow_dispatch):" "${root}/.github/workflows/release.yml")" 2

exit "${failed}"
