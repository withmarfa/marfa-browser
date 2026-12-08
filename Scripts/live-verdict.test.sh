#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
checker="${root}/Scripts/live-verdict.sh"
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

suite='"S.Suite"'
test_one='"S.Suite/aTest()/F.swift:3:6"'
test_two='"S.Suite/another()/F.swift:9:6"'

# event <kind> <test id>: one line of the stream, as `swift test --event-stream-output-path` writes it.
event() { printf '{"kind":"event","payload":{"kind":"%s","testID":%s,"messages":[]}}\n' "$1" "$2"; }
issue() { printf '{"kind":"event","payload":{"kind":"issueRecorded","testID":%s,"issue":{"isFailure":%s,"isKnown":%s},"messages":[]}}\n' "$1" "$2" "$3"; }

# verdict <stream>: `pass`, or `fail` followed by the one-line summary.
verdict() {
  printf '%s\n' "$1" >"${work}/events"
  if out="$("${checker}" run "${work}/events" 2>/dev/null)"; then echo "pass ${out}"; else echo "fail ${out}"; fi
}

ran="$(event runStarted null; event testStarted "${test_one}"; event testEnded "${test_one}"; event testStarted "${test_two}"; event testEnded "${test_two}"; event runEnded null)"
check "tests that ran pass" "$(verdict "${ran}")" "pass run: ran 2, skipped 0, failed 0"

skipped="$(event runStarted null; event testSkipped "${suite}"; event testSkipped "${test_one}"; event testSkipped "${test_two}"; event runEnded null)"
check "a run where every test was skipped fails" "$(verdict "${skipped}")" "fail run: ran 0, skipped 2, failed 0"

some="$(event runStarted null; event testEnded "${test_one}"; event testSkipped "${test_two}"; event runEnded null)"
check "one skipped test among those that ran fails" "$(verdict "${some}")" "fail run: ran 1, skipped 1, failed 0"

broken="$(event runStarted null; event testEnded "${test_one}"; issue "${test_one}" true false; event runEnded null)"
check "a failure fails" "$(verdict "${broken}")" "fail run: ran 1, skipped 0, failed 1"

known="$(event runStarted null; event testEnded "${test_one}"; issue "${test_one}" true true; issue "${test_one}" false false; event runEnded null)"
check "a known issue and a warning pass" "$(verdict "${known}")" "pass run: ran 1, skipped 0, failed 0"

crashed="$(event runStarted null; event testEnded "${test_one}")"
check "a run that never ends fails" "$(verdict "${crashed}")" "fail run: ran 1, skipped 0, failed 0"

check "no event stream fails" "$("${checker}" run "${work}/missing" >/dev/null 2>&1 && echo pass || echo fail)" fail

exit "${failed}"
