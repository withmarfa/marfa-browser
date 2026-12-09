#!/usr/bin/env bash
# Tests for check-workflows.sh on scratch trees: each rule fails with the file and line, and a clean tree passes.
set -euo pipefail

checker="$(cd "$(dirname "$0")" && pwd)/check-workflows.sh"
scratch="$(mktemp -d)"
trap 'rm -rf "${scratch}"' EXIT
failed=0

check() {
  if [[ "$2" == *"$3"* ]]; then
    echo "ok: $1"
  else
    echo "FAIL: $1: expected to find '$3' in:"
    echo "$2"
    failed=1
  fi
}

# verdict <root>: "pass", or the checker's messages.
verdict() {
  local out
  if out="$("${checker}" "$1" 2>&1)"; then echo pass; else echo "${out}"; fi
}

sha=0123456789abcdef0123456789abcdef01234567

# tree <name> <workflow file> <contents>: a scratch repository with one workflow in it.
tree() {
  local dir="${scratch}/$1"
  rm -rf "${dir}"
  mkdir -p "${dir}/.github/workflows"
  printf '%s\n' "$3" >"${dir}/.github/workflows/$2"
  printf '%s' "${dir}"
}

ci="name: CI
on:
  pull_request:
    types: [opened, synchronize]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@${sha} # v7.0.1
        with:
          persist-credentials: false
      - uses: ./.github/actions/local
      - name: Mentions uses and edited in a script
        run: |
          echo \"uses: actions/checkout@v4 edited\"
"
check "a pinned action, a local action and the words in a script" "$(verdict "$(tree clean ci.yml "${ci}")")" pass

check "a tag instead of a SHA, with file and line" \
  "$(verdict "$(tree tag ci.yml "${ci/@${sha} # v7.0.1/@v4}")")" ".github/workflows/ci.yml:9: \`uses: actions/checkout@v4\`"

check "a branch instead of a SHA" \
  "$(verdict "$(tree branch ci.yml "${ci/@${sha}/@main}")")" "uses: actions/checkout@main"

check "a short SHA" \
  "$(verdict "$(tree short ci.yml "${ci/@${sha}/@0123456}")")" "uses: actions/checkout@0123456"

check "a SHA with a capital letter" \
  "$(verdict "$(tree capital ci.yml "${ci/@${sha}/@0123456789ABCDEF0123456789abcdef01234567}")")" "is not pinned"

check "a 41-character SHA" \
  "$(verdict "$(tree long ci.yml "${ci/@${sha}/@${sha}0}")")" "is not pinned"

check "no version at all" \
  "$(verdict "$(tree bare ci.yml "${ci/@${sha} # v7.0.1/}")")" "uses: actions/checkout\`"

check "a docker image" \
  "$(verdict "$(tree docker ci.yml "${ci/actions\/checkout@${sha}/docker://alpine:3}")")" "docker://alpine:3"

check "a quoted pinned action passes" \
  "$(verdict "$(tree quoted ci.yml "${ci/actions\/checkout@${sha}/\"actions/checkout@${sha}\"}")")" pass

check "a reusable workflow that is pinned passes" \
  "$(verdict "$(tree reusable ci.yml "${ci/actions\/checkout@${sha}/org\/repo\/.github\/workflows\/x.yml@${sha}}")")" pass

check "a job's own uses: that is not pinned" \
  "$(verdict "$(tree job ci.yml "${ci}
  call:
    uses: org/repo/.github/workflows/x.yml@main")")" ".github/workflows/ci.yml:18:"

check "every unpinned action is listed" \
  "$(verdict "$(tree many ci.yml "${ci}
      - uses: a/b@v1
      - uses: c/d@v2")")" "uses: c/d@v2"

# --- edited ---------------------------------------------------------------------------------------------------

check "edited in a flow list, with file and line" \
  "$(verdict "$(tree edited-flow ci.yml "${ci/synchronize/edited}")")" ".github/workflows/ci.yml:4: only pr-description.yml"

block="name: Other
on:
  issues:
    types:
      - opened
      - edited
jobs:
  x:
    runs-on: ubuntu-latest
    steps:
      - run: true"
check "edited as a list item, with its line" \
  "$(verdict "$(tree edited-block other.yml "${block}")")" ".github/workflows/other.yml:6:"

check "edited on one line of on:" \
  "$(verdict "$(tree edited-inline other.yml "on: { issue_comment: { types: [edited] } }
jobs: {}")")" ".github/workflows/other.yml:1:"

check "edited in a later event of the same on: block" \
  "$(verdict "$(tree edited-later other.yml "on:
  push:
    branches: [main]
  pull_request_review_comment:
    types: [created, edited]
jobs: {}")")" ".github/workflows/other.yml:5:"

check "pr-description.yml may run on edited" \
  "$(verdict "$(tree description pr-description.yml "${ci/synchronize/edited}")")" pass

check "edited outside on: is not a trigger" \
  "$(verdict "$(tree edited-outside other.yml "on:
  push:
    branches: [main]
jobs:
  x:
    runs-on: ubuntu-latest
    steps:
      - run: echo edited")")" pass

check "a comment about edited in on: is not a trigger" \
  "$(verdict "$(tree edited-comment other.yml "on:
  # never edited
  push:
    branches: [main]
jobs: {}")")" pass

check "a name that contains edited is not a trigger" \
  "$(verdict "$(tree edited-name other.yml "on:
  push:
    branches: [pre-edited, unedited]
jobs: {}")")" pass

check "a .yaml file is read too" \
  "$(verdict "$(tree yaml-file other.yaml "${ci/synchronize/edited}")")" ".github/workflows/other.yaml:4:"

check "a repository with no workflows passes" "$(verdict "$(mkdir -p "${scratch}/none" && printf '%s' "${scratch}/none")")" pass

composite="$(tree composite ci.yml "${ci}")"
mkdir -p "${composite}/.github/actions/local"
printf 'runs:\n  using: composite\n  steps:\n    - uses: actions/cache@v4\n' >"${composite}/.github/actions/local/action.yml"
check "an unpinned action inside a composite action" "$(verdict "${composite}")" ".github/actions/local/action.yml:4:"

exit "${failed}"
