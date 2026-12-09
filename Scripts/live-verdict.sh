#!/usr/bin/env bash
# Decides whether a live test run passed, from the event stream that
# `swift test --event-stream-output-path <file>` writes.
#
# `swift test` exits 0 when every selected test was skipped, and the live tests skip themselves when their environment
# is missing, so a run passes only when at least one test ran, none was skipped and none failed.
#
#   Scripts/live-verdict.sh <label> <events.jsonl>
#
# Prints one line, `<label>: ran N, skipped N, failed N`, and exits 1 unless the run passed.
set -euo pipefail

[[ $# -eq 2 ]] || { echo "usage: $0 <label> <event-stream.jsonl>" >&2; exit 2; }
label="$1"
events="$2"
[[ -r "${events}" ]] || { echo "${label}: no event stream was written" >&2; exit 1; }

# A test function's id ends in `)/<file>:<line>:<column>`; a suite's id has no file.
counts="$(jq -rs '
  [.[] | select(.kind == "event") | .payload] as $events
  | ($events | any(.kind == "runEnded")) as $ended
  | def function: (.testID // "") | test("\\)/[^/]*:[0-9]+:[0-9]+$");
    ($events | map(select(.kind == "testEnded" and function) | .testID) | unique | length) as $ended_tests
  | ($events | map(select(.kind == "testSkipped" and function) | .testID) | unique | length) as $skipped
  | ($events | map(select(.kind == "issueRecorded" and .issue.isFailure and (.issue.isKnown | not))) | length) as $failed
  | "\($ended) \($ended_tests) \($skipped) \($failed)"
' "${events}")"
read -r ended ran skipped failed <<<"${counts}"

echo "${label}: ran ${ran}, skipped ${skipped}, failed ${failed}"
if [[ "${ended}" != true ]]; then
  echo "${label}: the run did not end" >&2
  exit 1
fi
if ((failed > 0)); then
  echo "${label}: ${failed} failures" >&2
  exit 1
fi
if ((ran == 0)); then
  echo "${label}: no live test ran" >&2
  exit 1
fi
if ((skipped > 0)); then
  echo "${label}: ${skipped} live tests were skipped, so their environment is not set as they need" >&2
  exit 1
fi
