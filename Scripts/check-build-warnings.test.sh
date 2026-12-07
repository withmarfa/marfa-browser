#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
checker="${root}/Scripts/check-build-warnings.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failed=0

check() {
  if [[ "$2" == "$3" ]]; then
    echo "ok: $1"
  else
    echo "FAIL: $1: expected $3, got $2"
    failed=1
  fi
}

# verdict <log text>: `pass`, or `fail` followed by the number of distinct warnings listed.
verdict() {
  local out
  printf '%s\n' "$1" >"${work}/log"
  if out="$("${checker}" "${work}/log" /r/repo 2>/dev/null)"; then
    echo pass
  else
    echo "fail $(grep -c '^::error' <<<"${out}")"
  fi
}

check "a clean log passes" "$(verdict '** BUILD SUCCEEDED **')" pass
check "a warning in a package fails" \
  "$(verdict '/r/repo/Packages/BrowserShell/Sources/BrowserShell/A.swift:50:33: warning: converting non-Sendable function value')" "fail 1"
check "a warning in the app fails" "$(verdict '/r/repo/App/AppRoot.swift:3:9: warning: variable was never used')" "fail 1"
check "the same warning printed twice is listed once" \
  "$(verdict '/r/repo/Packages/Core/A.swift:1:2: warning: x
/r/repo/Packages/Core/A.swift:1:2: warning: x')" "fail 1"
check "two different warnings are both listed" \
  "$(verdict '/r/repo/Packages/Core/A.swift:1:2: warning: x
/r/repo/Packages/Core/B.swift:1:2: warning: y')" "fail 2"
check "a warning in a dependency's checkout passes" \
  "$(verdict '/r/derived/SourcePackages/checkouts/marfa-swift/Sources/Marfa/A.swift:9:1: warning: x')" pass
check "a warning under a package's .build passes" \
  "$(verdict '/r/repo/Packages/Updates/.build/checkouts/Sparkle/A.swift:9:1: warning: x')" pass
check "a tool warning with no file passes" \
  "$(verdict '2026-12-07 01:02:20.797 appintentsmetadataprocessor[61401:1] warning: Metadata extraction skipped')" pass
check "a source line that quotes a warning passes" "$(verdict '    |  `- warning: converting non-Sendable')" pass
check "an error line passes this check" "$(verdict '/r/repo/Packages/Core/A.swift:1:2: error: x')" pass
check "a sibling folder with the same prefix passes" "$(verdict '/r/repo-other/Packages/Core/A.swift:1:2: warning: x')" pass

check "a resource tool warning with no line fails" "$(verdict '/r/repo/App/Assets.xcassets: warning: The image set has an unassigned child')" "fail 1"
check "a string catalog warning fails" \
  "$(verdict '/r/repo/Packages/BrowserDesign/Sources/BrowserDesign/Resources/Localizable.xcstrings: warning: x')" "fail 1"
check "a path with spaces fails" "$(verdict '/r/repo/Packages/Core/My File.swift:1:2: warning: x')" "fail 1"

exit "${failed}"
