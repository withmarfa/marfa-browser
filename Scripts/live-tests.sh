#!/usr/bin/env bash
# Runs the live tests of MarfaConnection, OwnerPages and LiveScreens against a throwaway Marfa that exists only for
# the run.
#
#   MARFA_SERVER_BIN=... MARFA_CLI=... MARFA_CORE_SCRIPTS=... Scripts/live-tests.sh <work folder>
#
# MARFA_SERVER_BIN and MARFA_CLI are the `marfa-server` and `marfa` of a marfa release, and MARFA_CORE_SCRIPTS is the
# `core/scripts` folder of the marfa commit that release was made from, whose `server-up.sh` boots the server. The work
# folder holds the build, the server's state and the pictures the screens test draws.
#
# The tests that delete items for good run only because `MARFA_LIVE_DELETES` repeats the throwaway server's address,
# so this script never runs them against any other Marfa. It fails when a live test fails and when a run has none
# that ran, or any that skipped (`live-verdict.sh`).
#
# The packages are tested at the versions the app ships: `Packages/*/Package.resolved` is not tracked, so each package is
# given the workspace's pins (`MarfaBrowser.xcworkspace/xcshareddata/swiftpm/Package.resolved`) and `swift test` is told
# to keep to them, instead of resolving the newest versions a `from:` range allows. A pin the package does not use is
# harmless. The copies are removed at the end, and a `Package.resolved` that was there is put back.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root}"

: "${MARFA_SERVER_BIN:?}" "${MARFA_CLI:?}" "${MARFA_CORE_SCRIPTS:?}"
[[ $# -eq 1 ]] || { echo "usage: $0 <work folder>" >&2; exit 2; }
work="$1"
mkdir -p "${work}"
work="$(cd "${work}" && pwd -P)"

app_pins="${root}/MarfaBrowser.xcworkspace/xcshareddata/swiftpm/Package.resolved"
[[ -f "${app_pins}" ]] || { echo "no ${app_pins}" >&2; exit 1; }
pinned=()

# pin_package <package>: the workspace's pins stand in for the package's own `Package.resolved` until the end.
pin_package() {
  local package="$1" resolved="Packages/$1/Package.resolved" candidate
  for candidate in ${pinned[@]+"${pinned[@]}"}; do [[ "${candidate}" == "${package}" ]] && return 0; done
  mkdir -p "${work}/resolved"
  if [[ -f "${resolved}" ]]; then cp "${resolved}" "${work}/resolved/${package}"; fi
  cp "${app_pins}" "${resolved}"
  pinned+=("${package}")
}

# shellcheck disable=SC2329 # Run by the EXIT trap.
cleanup() {
  local package
  for package in ${pinned[@]+"${pinned[@]}"}; do
    if [[ -f "${work}/resolved/${package}" ]]; then
      cp "${work}/resolved/${package}" "Packages/${package}/Package.resolved"
    else
      rm -f "Packages/${package}/Package.resolved"
    fi
  done
  "${MARFA_CORE_SCRIPTS}/server-down.sh" "${MARFA_SERVER_ENV}" || true
}

# Before the boot: one that fails partway has already started a server.
export MARFA_SERVER_ENV="${work}/server.env"
trap 'cleanup' EXIT
# Assigned first, because `eval` of an empty string would hide a failed boot.
server_env="$("${MARFA_CORE_SCRIPTS}/server-up.sh")"
eval "${server_env}"

# The tests and the CLI name this Marfa and no other. No keychain is read or written.
export MARFA_NO_KEYCHAIN=1 MARFA_API_URL="${MARFA_TEST_URL}" MARFA_API_KEY="${MARFA_TEST_KEY}"
export MARFA_LIVE_DELETES="${MARFA_API_URL}"
# Every live test shares this key, and each hydration reads `/keys/current`, so the suites pass the default of 200
# `/keys` requests a minute for one key. The general request limit stays as it is.
"${MARFA_CLI}" config set rate_limit_keys_requests 1000000

# make_item <type> <property>...: the new item's id.
make_item() {
  local type="$1" props=() property
  shift
  for property in "$@"; do props+=(--prop "${property}"); done
  "${MARFA_CLI}" --json items create --type "${type}" "${props[@]}" | jq -er '.item.id'
}

# A parent with two children, and with `count` other items, made for the tests that delete them for good.
make_family() {
  local count="$1" parent child children=() fillers=() index
  parent="$(make_item core.note "title=live parent")"
  for index in 1 2; do
    child="$(make_item core.note "title=live child ${index}")"
    "${MARFA_CLI}" edges create --from-id "${parent}" --to-id "${child}" --type parent-of >/dev/null
    children+=("${child}")
  done
  for ((index = 1; index <= count; index++)); do fillers+=("$(make_item core.note "title=live filler ${index}")"); done
  MARFA_LIVE_PARENT="${parent}"
  MARFA_LIVE_CHILDREN="$(IFS=,; echo "${children[*]}")"
  MARFA_LIVE_FILLERS="$(IFS=,; echo "${fillers[*]:-}")"
  export MARFA_LIVE_PARENT MARFA_LIVE_CHILDREN MARFA_LIVE_FILLERS
}

# run_package <package> <label> <swift test argument>...: swift-testing's result is read from its event stream.
run_package() {
  local package="$1" label="$2" status=0
  shift 2
  pin_package "${package}"
  swift test --disable-keychain --force-resolved-versions --package-path "Packages/${package}" --scratch-path "${work}/build/${package}" \
    --event-stream-output-path "${work}/${label}.jsonl" "$@" 2>&1 | tee "${work}/${label}.log" || status=$?
  # `swift test` exits 0 when every test was skipped, and non-zero for a failure the verdict also finds.
  Scripts/live-verdict.sh "${label}" "${work}/${label}.jsonl" || status=$?
  return "${status}"
}

verdict=0

# What the screens draw: a few items of the kinds the pictures need, which they only read.
make_item core.note "title=A note the screens draw" >/dev/null
make_item core.bookmark "title=A bookmark the screens draw" "url=https://example.com" >/dev/null
make_item core.task "title=A task the screens draw" >/dev/null
make_item core.collection "title=A collection the screens draw" >/dev/null
BROWSER_LIVE_RENDER_DIR="${work}/screens" run_package LiveScreens "LiveScreens" || verdict=1

# The parent and its children are deleted by one test, and by another with 20 other items beside them, so each test
# has a family of its own. A skipped build is the one the first run made.
parent_test='aDeleteIsPreviewedTrashedAndPurgedForItemsTheCopyDoesNotHold'
make_family 20
run_package MarfaConnection "MarfaConnection" --filter 'MarfaConnectionTests\.Live' --skip "${parent_test}" || verdict=1
make_family 0
run_package MarfaConnection "MarfaConnection-parent" --skip-build --filter "${parent_test}" || verdict=1

# A plugin is installed and removed for good only where MARFA_LIVE_DELETES repeats MARFA_API_URL, set above.
# A key is made and revoked only where MARFA_LIVE_DELETES repeats MARFA_API_URL, set above.
run_package OwnerPages "OwnerPages" --filter 'OwnerPagesTests\.Live' || verdict=1

exit "${verdict}"
