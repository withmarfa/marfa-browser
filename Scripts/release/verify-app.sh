#!/usr/bin/env bash
# Holds an exported app to what a release promises, before anything leaves the runner. Only verifies; signs nothing.
#
#   verify-app.sh <app> <version> <build> signed|adhoc
#
# The app is held to what the build set, not to what its own Info.plist says: KEYCHAIN_ACCESS_GROUP (empty or unset for no
# group) must be the group the app names and carries as its entitlement. `signed` also holds the app to the team in
# APPLE_TEAM_ID, the feed address DOWNLOADS_URL names and the public key SPARKLE_ED_PUBLIC_KEY.
set -euo pipefail

app="${1:?app}" version="${2:?version}" build="${3:?build}" mode="${4:?signed|adhoc}"
source "$(dirname "$0")/app-info.sh"
plist="$app/Contents/Info.plist"
failures=()
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() { failures+=("$1"); }

read_key() { /usr/libexec/PlistBuddy -c "Print :$1" "${2:-$plist}" 2>/dev/null || true; }

expect() {
  local key="$1" want="$2" got
  got=$(read_key "$key")
  [ "$got" = "$want" ] || fail "$key is \"$got\", not \"$want\"."
}

[ "$(basename "$app")" = "$APP_PRODUCT.app" ] || fail "The app is named \"$(basename "$app")\", not \"$APP_PRODUCT.app\"."
expect CFBundleIdentifier "$APP_BUNDLE_ID"
expect CFBundleDisplayName "$APP_DISPLAY_NAME"
expect CFBundleShortVersionString "$version"
expect CFBundleVersion "$build"
# The sign-in returns to the bundle identifier as a scheme, and `marfa` links open the app, both with the Editor role.
expect CFBundleURLTypes:0:CFBundleURLSchemes:0 "$APP_BUNDLE_ID"
expect CFBundleURLTypes:0:CFBundleTypeRole Editor
expect CFBundleURLTypes:1:CFBundleURLSchemes:0 marfa
expect CFBundleURLTypes:1:CFBundleTypeRole Editor
expect SUVerifyUpdateBeforeExtraction "true"
expect SURequireSignedFeed "true"
expect SUEnableAutomaticChecks "true"
[ -n "$(read_key SUPublicEDKey)" ] || fail "SUPublicEDKey is empty."
feed=$(read_key SUFeedURL)
[ -n "$feed" ] || fail "SUFeedURL is empty."
if [ "$mode" = signed ]; then
  : "${APPLE_TEAM_ID:?APPLE_TEAM_ID is not set}" "${DOWNLOADS_URL:?DOWNLOADS_URL is not set}"
  : "${SPARKLE_ED_PUBLIC_KEY:?SPARKLE_ED_PUBLIC_KEY is not set}"
  [ "$feed" = "${DOWNLOADS_URL}appcast.xml" ] || fail "SUFeedURL is not the release feed."
  [ "$(read_key SUPublicEDKey)" = "$SPARKLE_ED_PUBLIC_KEY" ] || fail "SUPublicEDKey is not the release's public key."
fi

# The app draws its icons from its own catalog; a package that brings these resource bundles back adds 13.5 MB nothing reads.
for bundle in Marfa_MarfaIcons Marfa_MarfaBrandIcons; do
  [ ! -e "$app/Contents/Resources/$bundle.bundle" ] || fail "The app carries $bundle.bundle, which nothing uses."
done

# The signature is verified as it stands, never repaired; --deep here only widens the check to the nested code.
codesign --verify --strict --deep "$app" 2>&1 || fail "The code signature does not verify."
# signature <code> <name>: the hardened runtime, and when signed, the release's team, Developer ID and a timestamp.
signature() {
  local details
  details=$(codesign -dvv "$1" 2>&1)
  grep -q "flags=0x[0-9a-f]*(.*runtime.*)" <<<"$details" || fail "$2's hardened runtime is not on."
  if [ "$mode" = signed ]; then
    grep -qx "TeamIdentifier=$APPLE_TEAM_ID" <<<"$details" || fail "$2 is not signed by the release's team."
    grep -q "^Authority=Developer ID Application" <<<"$details" || fail "$2 is not signed by a Developer ID Application identity."
    grep -q "^Timestamp=" <<<"$details" || fail "$2's signature has no secure timestamp."
  fi
}
signature "$app" "The app"

entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)
grep -q "com.apple.security.get-task-allow" <<<"$entitlements" && fail "The app carries com.apple.security.get-task-allow."
grep -q "com.apple.security.app-sandbox" <<<"$entitlements" && fail "The app carries the App Sandbox entitlement."

# The build's group, the app's Info.plist and the entitlement must agree. With a group, the app also needs a provisioning
# profile that allows it, unless it is signed ad hoc. With none, the app carries no such entitlement.
want="${KEYCHAIN_ACCESS_GROUP:-}"
[ "$(read_key KeychainAccessGroup)" = "$want" ] || fail "KeychainAccessGroup in Info.plist is not the group the build set."
printf '%s' "$entitlements" >"$work/entitlements.plist"
held=()
while value=$(/usr/libexec/PlistBuddy -c "Print :keychain-access-groups:${#held[@]}" "$work/entitlements.plist" 2>/dev/null); do
  held+=("$value")
done
if [ -n "$want" ]; then
  [ "${#held[@]}" -eq 1 ] && [ "${held[0]}" = "$want" ] \
    || fail "The keychain-access-groups entitlement is not exactly the group the build set."
  [ -f "$app/Contents/embedded.provisionprofile" ] || [ "$mode" = adhoc ] || fail "The app has no embedded provisioning profile."
elif grep -q "keychain-access-groups" <<<"$entitlements"; then
  fail "The app carries the keychain-access-groups entitlement, and the build set no group."
fi

# The Apple bridge's helper, which the setup package installs as a program of its own: the bridge's identifier and the
# apple-bridge version it holds, signed as the app is, with no profile and exactly the two entitlements its permissions
# need.
helper="$app/Contents/Helpers/Marfa Apple Bridge.app"
if [ -d "$helper" ]; then
  [ "$(read_key CFBundleIdentifier "$helper/Contents/Info.plist")" = "$BRIDGE_BUNDLE_ID" ] \
    || fail "The helper's CFBundleIdentifier is not $BRIDGE_BUNDLE_ID."
  for key in CFBundleShortVersionString CFBundleVersion; do
    [ "$(read_key "$key" "$helper/Contents/Info.plist")" = "$BRIDGE_VERSION" ] || fail "The helper's $key is not $BRIDGE_VERSION."
  done
  [ -x "$helper/Contents/MacOS/apple-bridge" ] || fail "The helper has no Contents/MacOS/apple-bridge."
  [ ! -e "$helper/Contents/embedded.provisionprofile" ] || fail "The helper carries a provisioning profile."
  signature "$helper" "The helper"
  codesign -d --entitlements - --xml "$helper" >"$work/helper.plist" 2>/dev/null || true
  helper_entitlements=$(/usr/libexec/PlistBuddy -c Print "$work/helper.plist" 2>/dev/null | grep -c '^    [^ ]' || true)
  [ "$helper_entitlements" = 2 ] \
    && [ "$(read_key com.apple.security.automation.apple-events "$work/helper.plist")" = true ] \
    && [ "$(read_key com.apple.security.personal-information.calendars "$work/helper.plist")" = true ] \
    || fail "The helper's entitlements are not exactly Apple events and calendars."
else
  fail "The app carries no Contents/Helpers/Marfa Apple Bridge.app."
fi

if [ ${#failures[@]} -gt 0 ]; then
  for failure in "${failures[@]}"; do
    echo "::error::$failure"
  done
  exit 1
fi
echo "$(basename "$app") $version ($build) is as the release promises."
