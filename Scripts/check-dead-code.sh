#!/usr/bin/env bash
# Finds code nothing uses, with Periphery over the index a Debug build of the workspace leaves in its derived data. It
# fails on a finding in a package listed in `clean_packages`, and lists the findings in every other package.
#
#   Scripts/check-dead-code.sh path/to/derived
#
# The derived data is the one the `xcodebuild test` in AGENTS.md's Build and test wrote. Periphery reads its index and
# builds nothing. It sees only what a Debug build compiles, so a use inside `#if !DEBUG` is not a use to it; mark such a
# declaration with `// periphery:ignore - <why>`. What Periphery cannot see used is kept by `.periphery.yml`.
#
# A package is clean when it has no unused declaration, no property that is only assigned, and no `public` declaration
# that no production code outside the package uses (a test's use does not count, so a declaration used only by its
# tests is `internal`). `TestSupport` is the exception: its `public` declarations serve the test targets, so only unused
# code counts there. When a package is clean, add it to `clean_packages`.
set -euo pipefail

# One list, so a package joins the check by being added here.
clean_packages=(Updates ItemLinks AppSettings Setup OwnerPages BrowserCore BrowserDesign MarfaConnection ItemEditor BrowserShell App TestSupport)

# Periphery's release archive and its checksum, so the tool is as pinned as every other dependency.
periphery_version=3.8.0
periphery_sha256=07d4e286e31dd79164df39097e0b59f533c94badbe18158464a455ea88a166d7

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root}"

if (($# != 1)); then
  echo "usage: Scripts/check-dead-code.sh path/to/derived" >&2
  exit 2
fi
index="$1/Index.noindex/DataStore"
if [[ ! -d "${index}" || -z "$(find "${index}" -type f -print -quit)" ]]; then
  echo "check-dead-code.sh: no index at ${index}; run the xcodebuild test command in AGENTS.md first, with this derived data path" >&2
  exit 2
fi

home="${PERIPHERY_HOME:-${TMPDIR:-/tmp}/marfa-browser-periphery}/${periphery_version}"
periphery="${home}/periphery"
if [[ ! -x "${periphery}" ]]; then
  mkdir -p "${home}"
  archive="${home}/periphery.zip"
  curl -fsSL -o "${archive}" \
    "https://github.com/peripheryapp/periphery/releases/download/${periphery_version}/periphery-${periphery_version}.zip"
  echo "${periphery_sha256}  ${archive}" | shasum -a 256 -c - >/dev/null
  unzip -q -o "${archive}" -d "${home}"
fi

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

scan() {
  local output="$1"
  shift
  "${periphery}" scan --skip-build --index-store-path "${index}" --format json --write-results "${output}" "$@" >/dev/null
}

# Every use counts, a test's too: this run finds what nothing uses.
scan "${work}/used.json"

# The same index with the packages' own tests left out, so a declaration only a test uses shows as unused and a
# `public` one only its package uses shows as redundant. `LiveScreens` is all tests and uses other packages' API.
excludes=()
for tests in Packages/*/Tests/; do
  [[ "${tests}" == Packages/LiveScreens/* ]] || excludes+=(--index-exclude "${tests}**")
done
scan "${work}/production.json" "${excludes[@]}"

python3 -I Scripts/dead-code-findings.py "$(IFS=,; echo "${clean_packages[*]-}")" "${work}/used.json" "${work}/production.json"
