#!/usr/bin/env bash
# The format lint CI runs, and the one to run before a push.
#
#   Scripts/lint.sh              # every rule, with the Mac's swift-format
#   Scripts/lint.sh --portable   # every rule that answers the same on Linux
#
# `BeginDocumentationCommentWithOneLineSummary` splits sentences differently in swift-format on Linux, so the Linux
# job runs `--portable` and the Mac job every rule. Run it without a flag before a push.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root}"

configuration=".swift-format"
case "${1:-}" in
  "") ;;
  --portable)
    configuration="$(mktemp)"
    trap 'rm -f "${configuration}"' EXIT
    sed -E 's/("BeginDocumentationCommentWithOneLineSummary":) true/\1 false/' .swift-format >"${configuration}"
    if cmp -s .swift-format "${configuration}"; then
      echo "lint.sh: .swift-format no longer turns BeginDocumentationCommentWithOneLineSummary on, so --portable has nothing to turn off" >&2
      exit 1
    fi
    ;;
  *)
    echo "usage: Scripts/lint.sh [--portable]" >&2
    exit 2
    ;;
esac

swift format lint --strict --configuration "${configuration}" -r App Packages Scripts/release/*.swift

# The package's CopyDriver is the app's one path that sends the queue and fills the copy; the app reaches it through
# CopyKeeping in MarfaConnection. The one fill the app asks the driver for is the one Download Again needs from the start.
if drains="$(grep -rnE --include='*.swift' '(drain|hydrate)\(' App Packages/*/Sources \
  | grep -vE '/Connection\.swift:.*\{ try await [$]0\.hydrate\([$]0\.hydration\) \}$')"; then
  echo "lint.sh: only the package's CopyDriver sends the queue or fills the copy; write through CopyKeeping instead:" >&2
  echo "${drains}" >&2
  exit 1
fi

# The Code Review Rules a script can hold: singletons, URLSession, #available, try!, each target's Swift settings, what a
# package depends on and the size of each guidance file. `Scripts/check-workflows.sh` holds the two for workflows.
Scripts/check-rules.sh
