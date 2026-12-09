#!/usr/bin/env bash
# Marks a tag's GitHub release withdrawn, or refuses to publish a tag whose release is marked so.
#
#   withdraw-release.sh mark <tag>       makes the release a pre-release whose notes start with the withdrawn line
#   withdraw-release.sh refuse <tag>     fails when the release's notes start with that line
#
# Uses gh with GH_TOKEN and GH_REPO. A rerun of `mark` adds the line once. A tag with no GitHub release is reported and
# skipped by `mark`, so the appcast can still be withdrawn, and passes `refuse`, since it was never published.
set -euo pipefail

command="${1:-}" tag="${2:-}"
if [ -z "$tag" ] || { [ "$command" != mark ] && [ "$command" != refuse ]; }; then
  echo "usage: withdraw-release.sh mark|refuse <tag>" >&2
  exit 2
fi
line='> **Withdrawn:** This version is no longer offered as an update. Use a later version.'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if ! gh release view "$tag" --json body --jq .body >"$work/body" 2>"$work/error"; then
  if grep -q 'release not found' "$work/error"; then
    if [ "$command" = mark ]; then echo "::warning::$tag has no GitHub release, so only the appcast changes."; fi
    exit 0
  fi
  cat "$work/error" >&2
  echo "::error::Could not read the GitHub release of $tag."
  exit 1
fi

withdrawn=false
if [ "$(head -n 1 "$work/body" | tr -d '\r')" = "$line" ]; then withdrawn=true; fi

if [ "$command" = refuse ]; then
  if [ "$withdrawn" = true ]; then
    echo "::error::$tag was withdrawn, and publishing it again would put it back in the appcast. Release a higher version instead."
    exit 1
  fi
  echo "$tag is not withdrawn."
  exit 0
fi

if [ "$withdrawn" = true ]; then
  cp "$work/body" "$work/notes"
else
  { printf '%s\n\n' "$line"; cat "$work/body"; } >"$work/notes"
fi
gh release edit "$tag" --prerelease --notes-file "$work/notes" >/dev/null
echo "Marked the GitHub release of $tag as a withdrawn pre-release."
