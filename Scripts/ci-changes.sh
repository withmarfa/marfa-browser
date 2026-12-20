#!/usr/bin/env bash
# Whether a change can affect `Build and test`, and whether it can affect what only a Release build shows.
#
#   Scripts/ci-changes.sh                    # in CI: writes validate=true|false and release=true|false to GITHUB_OUTPUT
#   Scripts/ci-changes.sh - [validate|release]   # prints that answer for NUL-separated paths on stdin (default validate)
#
# `release` is true for a change to what a Release build alone can break, and `Build and test` archives Release ad hoc
# and verifies the app only then. The release workflow archives, verifies and warning-checks every tag's build before
# anything is published, so a break no rule here predicts stops that run and ships nothing. The paths are what the
# release signs or links (the release workflow and CI, `Scripts/release/`, `Scripts/configure`, `Config/`,
# `App/Info.plist`, `App/Entitlements/`, the Xcode project and workspace, `Packages/Updates/`, any `Package.swift` and
# any `Package.resolved`), the three package files that `App/AppRoot.swift` calls only in its Release branches
# (`LocalPrograms.swift`, `SignInMethod.swift` and `DefaultLinkOffer.swift`), and any Swift file that holds code only
# one configuration compiles: `#if !DEBUG`, or `#if DEBUG` with an `#else`. Any other path, such as another package
# source, builds as it does in Debug.
#
# A push to main is classified only when the commit before it had a green `ci.yml` run, so a commit
# that touches nothing the job reads never shows green on top of one that was red or unchecked.
set -euo pipefail

affects() {
  case "$1" in
    Scripts/ci-changes.sh | .github/workflows/*) return 0 ;;
    .github/*) return 1 ;;
    fixtures/* | */fixtures/*) return 0 ;;
    *.md | LICENSE | .claude/* | .codex/* | .githooks/*) return 1 ;;
    *) return 0 ;;
  esac
}

# release_only_code <path>: true when a Swift file, as it was before or is after the change, holds code that only
# Release or only Debug compiles. CHANGES_ORIGIN and HEAD name the two commits; with neither (the stdin mode) the file
# on disk under CI_CHANGES_ROOT is read.
release_only_code() {
  local rev blob text="" read=false
  [[ "$1" == *.swift ]] || return 1
  if [[ -n "${CHANGES_ORIGIN:-}" ]]; then
    for rev in "${CHANGES_ORIGIN}" "${HEAD}"; do
      if blob="$(git show "${rev}:$1" 2>/dev/null)"; then
        read=true
        text+="${blob}"$'\n'
      fi
    done
    # A path in the diff that neither revision yields cannot be told from Release-only code.
    [[ "${read}" == true ]] || return 0
  else
    text="$(cat "${CI_CHANGES_ROOT:-.}/$1" 2>/dev/null || true)"
  fi
  grep -Eq '^[[:space:]]*#if !DEBUG' <<<"${text}" ||
    { grep -Eq '^[[:space:]]*#if DEBUG' <<<"${text}" && grep -Eq '^[[:space:]]*#else' <<<"${text}"; }
}

releases() {
  case "$1" in
    .github/workflows/release.yml | .github/workflows/ci.yml | Scripts/ci-changes.sh | Scripts/configure | Scripts/release/* | Config/* | App/Info.plist) return 0 ;;
    App/Entitlements/* | AppleBridgeHelper/* | MarfaBrowser.xcodeproj/* | MarfaBrowser.xcworkspace/* | Packages/Updates/*) return 0 ;;
    Package.swift | */Package.swift | Package.resolved | */Package.resolved) return 0 ;;
    Packages/Setup/Sources/Setup/LocalPrograms.swift) return 0 ;;
    Packages/MarfaConnection/Sources/MarfaConnection/SignInMethod.swift) return 0 ;;
    Packages/ItemLinks/Sources/ItemLinks/DefaultLinkOffer.swift) return 0 ;;
    *) release_only_code "$1" ;;
  esac
}

# answer <affects|releases>: true when any path read from stdin satisfies the predicate.
answer() {
  local predicate="$1" path seen=false
  while IFS= read -r -d '' path; do
    seen=true
    if "${predicate}" "${path}"; then
      echo true
      return
    fi
  done
  # An empty diff cannot be told apart from an unread one.
  if [[ "${seen}" == true ]]; then echo false; else echo true; fi
}

previous_green() {
  local count
  count="$(gh api "repos/${GITHUB_REPOSITORY}/actions/workflows/ci.yml/runs?head_sha=${BASE}&event=push&branch=main&status=success&per_page=1" --jq .total_count)" || return 1
  [[ "${count}" =~ ^[0-9]+$ ]] && ((count > 0))
}

# Prints the validate answer, then the release answer.
classify() {
  local list
  [[ "${BASE:-}" =~ ^[0-9a-f]{40}$ && "${HEAD:-}" =~ ^[0-9a-f]{40}$ ]] || return 1
  if [[ "${GITHUB_EVENT_NAME}" == push ]]; then
    git merge-base --is-ancestor "${BASE}" "${HEAD}" || return 1
    previous_green || return 1
  fi
  CHANGES_ORIGIN="$(git merge-base "${BASE}" "${HEAD}")" || return 1
  export CHANGES_ORIGIN
  list="$(mktemp)"
  if git diff --name-only --no-renames -z "${BASE}...${HEAD}" -- >"${list}"; then
    answer affects <"${list}"
    answer releases <"${list}"
    rm -f "${list}"
  else
    rm -f "${list}"
    return 1
  fi
}

if [[ "${1:-}" == - ]]; then
  case "${2:-validate}" in
    validate) answer affects ;;
    release) answer releases ;;
    *) echo "usage: ci-changes.sh - [validate|release]" >&2; exit 2 ;;
  esac
  exit
fi

validate=true release=true
case "${GITHUB_EVENT_NAME:-}" in
  pull_request | push)
    if answers="$(classify)"; then
      validate="$(sed -n 1p <<<"${answers}")"
      release="$(sed -n 2p <<<"${answers}")"
    else
      echo "Could not classify the change; running the job."
    fi
    ;;
esac
echo "validate=${validate}"
echo "release=${release}"
{
  echo "validate=${validate}"
  echo "release=${release}"
} >>"${GITHUB_OUTPUT:-/dev/null}"
