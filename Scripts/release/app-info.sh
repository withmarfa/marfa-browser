#!/usr/bin/env bash
# Reads the app's names from Config/Base.xcconfig, the one place that holds them, and the project's from the repository's
# root, so no release script spells them.
#
#   source Scripts/release/app-info.sh
#
# Sets APP_PRODUCT (PRODUCT_NAME, which names the app bundle; it holds a space, so quote it), APP_PROJECT (the name of
# the one Xcode project, which its scheme shares), the release's APP_DISPLAY_NAME and APP_BUNDLE_ID, the Apple bridge
# helper's BRIDGE_BUNDLE_ID and BRIDGE_VERSION, and APP_DOWNLOAD_NAME (the display name with hyphens for spaces, which
# names the disk image, so that a download reads the same everywhere: GitHub turns a space in a file name into a dot).
# Run on its own, it prints them as KEY=value lines.

_app_info_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

_app_info_read() {
  local value
  value=$(sed -n "s/^$1 *= *//p" "$_app_info_root/Config/Base.xcconfig" | head -1 | sed 's/[[:space:]]*$//')
  if [ -z "$value" ]; then
    echo "::error::Config/Base.xcconfig sets no $1." >&2
    return 1
  fi
  printf '%s' "$value"
}

_app_info_project() {
  local projects=("$_app_info_root"/*.xcodeproj)
  if [ "${#projects[@]}" -ne 1 ] || [ ! -d "${projects[0]}" ]; then
    echo "::error::The repository's root holds no single Xcode project." >&2
    return 1
  fi
  basename "${projects[0]}" .xcodeproj
}

APP_PRODUCT=$(_app_info_read PRODUCT_NAME)
APP_PROJECT=$(_app_info_project)
APP_DISPLAY_NAME=$(_app_info_read APP_DISPLAY_NAME)
APP_BUNDLE_ID=$(_app_info_read PRODUCT_BUNDLE_IDENTIFIER)
BRIDGE_BUNDLE_ID=$(_app_info_read APPLE_BRIDGE_BUNDLE_IDENTIFIER)
BRIDGE_VERSION=$(_app_info_read APPLE_BRIDGE_VERSION)
APP_DOWNLOAD_NAME=${APP_DISPLAY_NAME//[[:space:]]/-}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  printf 'APP_PRODUCT=%s\nAPP_PROJECT=%s\nAPP_DISPLAY_NAME=%s\nAPP_BUNDLE_ID=%s\nBRIDGE_BUNDLE_ID=%s\nBRIDGE_VERSION=%s\nAPP_DOWNLOAD_NAME=%s\n' \
    "$APP_PRODUCT" "$APP_PROJECT" "$APP_DISPLAY_NAME" "$APP_BUNDLE_ID" "$BRIDGE_BUNDLE_ID" "$BRIDGE_VERSION" "$APP_DOWNLOAD_NAME"
fi
