#!/usr/bin/env bash
# Holds the dependency pins to one version each. Every local package that depends on marfa-swift, the Xcode project
# (which the app target imports Marfa through) and both committed Package.resolved files (the project's, and the
# workspace's, which the tests are built from) must name the same marfa-swift; the setup package, the project (whose
# Apple bridge helper imports AppleBridge), both files and the helper's version (APPLE_BRIDGE_VERSION in
# Config/Base.xcconfig) the same apple-bridge; and the update package and both files the same Sparkle. It also fails
# while the workspace builds against a local marfa-swift (Scripts/local-marfa-swift), so the override never reaches a
# pull request.
#
#   Scripts/check-pins.sh
set -euo pipefail

cd "$(dirname "$0")/.."
if grep -q 'marfa-swift' ./*.xcworkspace/contents.xcworkspacedata; then
  echo "check-pins.sh: the workspace builds against a local marfa-swift. Run Scripts/local-marfa-swift --undo before you push." >&2
  exit 1
fi
resolved_files=("$(ls ./*.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved)" "$(ls ./*.xcworkspace/xcshareddata/swiftpm/Package.resolved)")
project="$(ls ./*.xcodeproj/project.pbxproj)"
problems=()

package_version() {
  sed -n "s|.*\"https://github.com/$1\", exact: \"\\([0-9.]*\\)\".*|\\1|p" "$2"
}

project_version() {
  awk -v url="$1" 'index($0, "repositoryURL = \"https://github.com/" url "\"") {found = 1} found && /version = / {gsub(/[;[:space:]]|version|=/, ""); print; exit}' "${project}"
}

resolved_version() {
  jq -r --arg id "$1" '.pins[] | select(.identity == $id) | .state.version // empty' "$2"
}

check() {
  local what="$1" want="$2" got="$3"
  if [[ -z "${got}" ]]; then
    problems+=("${what}: no version found")
  elif [[ "${got}" != "${want}" ]]; then
    problems+=("${what}: ${got}, not ${want}")
  fi
}

marfa="$(package_version withmarfa/marfa-swift Packages/BrowserCore/Package.swift)"
bridge="$(package_version withmarfa/apple-bridge Packages/Setup/Package.swift)"
sparkle="$(package_version sparkle-project/Sparkle Packages/Updates/Package.swift)"
[[ -n "${marfa}" ]] || problems+=("Packages/BrowserCore/Package.swift does not pin marfa-swift to an exact version")
[[ -n "${bridge}" ]] || problems+=("Packages/Setup/Package.swift does not pin apple-bridge to an exact version")
for manifest in Packages/*/Package.swift; do
  if grep -q 'withmarfa/marfa-swift' "${manifest}"; then
    check "${manifest} (marfa-swift)" "${marfa}" "$(package_version withmarfa/marfa-swift "${manifest}")"
  fi
done
[[ -n "${sparkle}" ]] || problems+=("Packages/Updates/Package.swift does not pin Sparkle to an exact version")

check "${project} (marfa-swift)" "${marfa}" "$(project_version withmarfa/marfa-swift)"
check "${project} (apple-bridge)" "${bridge}" "$(project_version withmarfa/apple-bridge)"
check "Config/Base.xcconfig (APPLE_BRIDGE_VERSION)" "${bridge}" "$(sed -n 's/^APPLE_BRIDGE_VERSION *= *\([0-9.]*\).*/\1/p' Config/Base.xcconfig)"
for resolved in "${resolved_files[@]}"; do
  check "${resolved} (marfa-swift)" "${marfa}" "$(resolved_version marfa-swift "${resolved}")"
  check "${resolved} (apple-bridge)" "${bridge}" "$(resolved_version apple-bridge "${resolved}")"
  check "${resolved} (sparkle)" "${sparkle}" "$(resolved_version sparkle "${resolved}")"
done

if ((${#problems[@]} > 0)); then
  printf 'check-pins.sh: %s\n' "${problems[@]}" >&2
  exit 1
fi
echo "Pins agree: marfa-swift ${marfa}, apple-bridge ${bridge}, Sparkle ${sparkle}."
