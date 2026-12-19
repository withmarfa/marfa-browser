#!/usr/bin/env bash
# Holds a Debug build to what a build from a clone promises: no keychain access group, no update feed and no key unless
# the build was given them, a bundle identifier of its own (and its Apple bridge helper's), and the two URL schemes the
# app claims. Reads the app's
# signature and Info.plist, and changes nothing.
#
#   Scripts/check-build.sh <app> [expected keychain access group]
#
# With no group given, the app must claim no `keychain-access-groups` entitlement. With one, it must claim exactly that.
set -euo pipefail

app="${1:?app}" group="${2:-}"
[[ -d "${app}" ]] || { echo "check-build.sh: ${app} is not an app" >&2; exit 1; }
plist="${app}/Contents/Info.plist"
entitlements="$(codesign -d --entitlements - --xml "${app}" 2>/dev/null || true)"
problems=()

# codesign prints a line before the property list.
claimed=""
if [[ "${entitlements}" == *"<?xml"* ]]; then
  claimed="$(printf '<?xml%s' "${entitlements#*<?xml}" | /usr/bin/plutil -extract keychain-access-groups.0 raw -o - - 2>/dev/null || true)"
fi

if [[ -z "${group}" && -n "${claimed}" ]]; then
  problems+=("the app claims the keychain access group ${claimed} though none was given")
elif [[ -n "${group}" && "${claimed}" != "${group}" ]]; then
  problems+=("the app claims \"${claimed}\", not the keychain access group ${group}")
fi

if [[ -z "${group}" ]]; then
  for key in SUFeedURL SUPublicEDKey KeychainAccessGroup; do
    value="$(/usr/libexec/PlistBuddy -c "Print :${key}" "${plist}" 2>/dev/null || true)"
    [[ -z "${value}" ]] || problems+=("${key} is set, and a build from a clone sets none")
  done
fi

# A Debug build keeps its own bundle identifier, so it never shares the released app's settings or local copies.
source "$(dirname "$0")/release/app-info.sh"
bundle_id="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "${plist}" 2>/dev/null || true)"
[[ -n "${bundle_id}" && "${bundle_id}" != "${APP_BUNDLE_ID}" ]] \
  || problems+=("the app has the released app's bundle identifier ${APP_BUNDLE_ID}, or none")

# The Apple bridge's helper extends the Debug app's identifier, so a Debug build's bridge never takes the released
# bridge's place or its permissions.
helper_id="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "${app}/Contents/Helpers/Marfa Apple Bridge.app/Contents/Info.plist" 2>/dev/null || true)"
[[ "${helper_id}" == "${bundle_id}.apple-bridge" && "${helper_id}" == *.debug.apple-bridge ]] \
  || problems+=("the Apple bridge's helper has the bundle identifier \"${helper_id}\", not ${bundle_id}.apple-bridge ending .debug.apple-bridge")

# The sign-in returns to the bundle identifier as a scheme, and `marfa` links open the app, both with the Editor role.
for entry in "0:${bundle_id}" "1:marfa"; do
  index="${entry%%:*}" scheme="${entry#*:}"
  [[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleURLTypes:${index}:CFBundleURLSchemes:0" "${plist}" 2>/dev/null || true)" == "${scheme}" ]] \
    || problems+=("the app does not declare the URL scheme ${scheme}")
  [[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleURLTypes:${index}:CFBundleTypeRole" "${plist}" 2>/dev/null || true)" == "Editor" ]] \
    || problems+=("the URL scheme ${scheme} does not have the Editor role")
done

# The app draws its icons from its own catalog; a package that brings these resource bundles back adds 13.5 MB nothing reads.
for bundle in Marfa_MarfaIcons Marfa_MarfaBrandIcons; do
  [[ ! -e "${app}/Contents/Resources/${bundle}.bundle" ]] || problems+=("the app carries ${bundle}.bundle, which nothing uses")
done

if ((${#problems[@]} > 0)); then
  printf 'check-build.sh: %s\n' "${problems[@]}" >&2
  exit 1
fi
echo "$(basename "${app}") carries what a build from a clone should."
