#!/usr/bin/env bash
# Opens the disk image as a person's Mac does and assesses the app inside it. Only verifies; signs and changes nothing.
#
#   verify-image.sh <disk image> signed|adhoc
#
# The image is attached read-only and hidden from Finder, at a folder of its own, and detached on every exit. `codesign`
# must accept the app. `signed` also needs Gatekeeper to accept it: an app signed ad hoc is never accepted, so `adhoc`
# stops at `codesign`.
set -euo pipefail

dmg="${1:?disk image}" mode="${2:?signed|adhoc}"
case "$mode" in
  signed | adhoc) ;;
  *)
    echo "Mode is \"$mode\", not signed or adhoc." >&2
    exit 2
    ;;
esac
source "$(dirname "$0")/app-info.sh"

mountpoint=$(mktemp -d)
attached=false

detach() {
  local attempts=3
  while ((attempts-- > 0)); do
    if hdiutil detach "$mountpoint" -quiet; then return 0; fi
    sleep 2
  done
  hdiutil detach "$mountpoint" -force -quiet
}

cleanup() {
  if [ "$attached" = true ]; then detach || echo "::warning::The disk image at $mountpoint did not detach." >&2; fi
  rmdir "$mountpoint" 2>/dev/null || true
}
trap cleanup EXIT

hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mountpoint" "$dmg" >/dev/null
attached=true

app="$mountpoint/$APP_PRODUCT.app"
if [ ! -d "$app" ]; then
  echo "::error::The disk image holds no \"$APP_PRODUCT.app\"." >&2
  exit 1
fi

codesign --verify --strict --deep --verbose=2 "$app"
if [ "$mode" = signed ]; then
  spctl -a -t exec -vv "$app"
fi
echo "The app in $(basename "$dmg") passes."
