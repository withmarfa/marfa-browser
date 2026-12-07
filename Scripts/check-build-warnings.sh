#!/usr/bin/env bash
# Fails when an `xcodebuild` log holds a compiler warning in this repository's own code.
#
#   Scripts/check-build-warnings.sh <log> [<repository root>]
#
# Every `Package.swift` and `Config/Base.xcconfig` turn warnings into errors, and they do reach a local package, but
# the compiler still prints a few diagnostics as plain warnings under them (three in `ItemPageView.swift`, for a
# non-Sendable closure converted in a conditional expression, passed `Build and test`). This reads the log instead.
# It counts a `warning:` that names a file under `App/` or `Packages/`, and ignores a package's own checkouts under
# `.build/` and everything outside the repository, such as marfa-swift and Sparkle in the derived data's
# `SourcePackages`.
set -euo pipefail

log="${1:?usage: check-build-warnings.sh <log> [<repository root>]}"
root="${2:-$(cd "$(dirname "$0")/.." && pwd)}"

found="$(
  awk -v root="${root}" '
    index($0, root "/App/") == 1 || index($0, root "/Packages/") == 1 {
      if (index($0, "/.build/") == 0 && $0 ~ /:[0-9]+:[0-9]+: warning: /) print
    }
  ' "${log}" | sort -u
)"

if [[ -n "${found}" ]]; then
  while IFS= read -r warning; do
    echo "::error title=Compiler warning::${warning#"${root}"/}"
  done <<<"${found}"
  echo "The build printed warnings in the app or a local package. Warnings are errors here: fix each one." >&2
  exit 1
fi
echo "The build printed no warnings in the app or a local package."
