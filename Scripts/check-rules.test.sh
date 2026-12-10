#!/usr/bin/env bash
# Tests for check-rules.sh on scratch trees: a clean tree passes, and each rule fails with the file and line.
set -euo pipefail

checker="$(cd "$(dirname "$0")" && pwd)/check-rules.sh"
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

features=(NonisolatedNonsendingByDefault InferIsolatedConformances MemberImportVisibility)

# settings <skip>: a swiftSettings list, leaving out the one setting named by <skip>.
settings() {
  local skip="${1:-}" line
  echo '            swiftSettings: ['
  [[ "${skip}" == v6 ]] || echo '                .swiftLanguageMode(.v6), .treatAllWarnings(as: .error),'
  for feature in "${features[@]}"; do
    [[ "${skip}" == "${feature}" ]] && continue
    line="                .enableUpcomingFeature(\"${feature}\"),"
    echo "${line}"
  done
  echo '            ]'
}

# manifest <path> <package name> <test target setting to skip> <dependency package>...
manifest() {
  local path="$1" name="$2" skip="$3"
  shift 3
  mkdir -p "$(dirname "${path}")"
  {
    echo '// swift-tools-version: 6.4'
    echo 'import PackageDescription'
    echo "let package = Package("
    echo "    name: \"${name}\","
    echo '    dependencies: ['
    local dependency
    for dependency in "$@"; do
      echo "        .package(path: \"../${dependency}\"),"
    done
    echo '    ],'
    echo '    targets: ['
    echo '        .target('
    echo "            name: \"${name}\","
    settings
    echo '        ),'
    echo '        .testTarget('
    echo "            name: \"${name}Tests\","
    settings "${skip}"
    echo '        ),'
    echo '    ]'
    echo ')'
  } >"${path}"
}

# A tree that meets every rule.
fresh() {
  local root="$1"
  rm -rf "${root}"
  mkdir -p "${root}/App" "${root}/Packages"
  echo 'struct AppRoot {}' >"${root}/App/AppRoot.swift"
  local package
  for package in BrowserCore BrowserDesign MarfaConnection BrowserShell AppSettings ItemLinks LiveScreens; do
    mkdir -p "${root}/Packages/${package}/Sources/${package}" "${root}/Packages/${package}/Tests/${package}Tests"
    echo 'struct Thing {}' >"${root}/Packages/${package}/Sources/${package}/Thing.swift"
  done
  manifest "${root}/Packages/BrowserCore/Package.swift" BrowserCore none
  manifest "${root}/Packages/BrowserDesign/Package.swift" BrowserDesign none
  manifest "${root}/Packages/MarfaConnection/Package.swift" MarfaConnection none BrowserCore
  manifest "${root}/Packages/BrowserShell/Package.swift" BrowserShell none BrowserCore BrowserDesign
  manifest "${root}/Packages/ItemLinks/Package.swift" ItemLinks none BrowserCore
  manifest "${root}/Packages/AppSettings/Package.swift" AppSettings none BrowserCore BrowserDesign ItemLinks
  manifest "${root}/Packages/LiveScreens/Package.swift" LiveScreens none BrowserCore BrowserDesign BrowserShell MarfaConnection
  echo '# Notes' >"${root}/AGENTS.md"
  ln -s AGENTS.md "${root}/CLAUDE.md"
}

# case_tree <name>: a fresh tree for one case, which the case then spoils.
case_tree() {
  tree="${scratch}/$1"
  fresh "${tree}"
}

# bytes <file> <count>: a file of exactly that many bytes.
bytes() {
  head -c "$2" /dev/zero | tr '\0' 'x' >"$1"
}

case_tree clean
check "a tree that meets every rule" "$(verdict "${tree}")" pass

# --- singleton, URLSession, #available, try! -----------------------------------------------------------------

case_tree shared-app
printf 'enum Store {\n    static let shared = Store()\n}\n' >"${tree}/App/Store.swift"
check "static let shared in the app, with its file and line" "$(verdict "${tree}")" "App/Store.swift:2:"

case_tree shared-package
printf 'enum Store {\n    static  var shared = 1\n}\n' >"${tree}/Packages/BrowserShell/Sources/BrowserShell/Store.swift"
check "static var shared in a package, with its file and line" "$(verdict "${tree}")" "Packages/BrowserShell/Sources/BrowserShell/Store.swift:2:"

case_tree shared-name
printf 'enum Store {\n    static let sharedKey = 1\n}\n' >"${tree}/App/Store.swift"
check "a name that only starts with shared is fine" "$(verdict "${tree}")" pass

case_tree session-other
printf 'import Foundation\nlet s = URLSession.shared\n' >"${tree}/Packages/ItemLinks/Sources/ItemLinks/Net.swift"
check "URLSession outside MarfaConnection" "$(verdict "${tree}")" "Packages/ItemLinks/Sources/ItemLinks/Net.swift:2:"

case_tree session-app
printf 'let s = URLSession(configuration: .default)\n' >"${tree}/App/Net.swift"
check "URLSession in the app" "$(verdict "${tree}")" "App/Net.swift:1:"

case_tree session-test
printf 'let s = URLSession(configuration: .default)\n' >"${tree}/Packages/BrowserShell/Tests/BrowserShellTests/Net.swift"
check "URLSession in another package's tests" "$(verdict "${tree}")" "BrowserShellTests/Net.swift:1:"

case_tree session-own
printf 'let s = URLSession(configuration: .default)\n' >"${tree}/Packages/MarfaConnection/Sources/MarfaConnection/Net.swift"
check "URLSession in MarfaConnection is allowed" "$(verdict "${tree}")" pass

case_tree defaults-standard
printf 'struct Store {\n    init(name: String, defaults: UserDefaults = .standard) {}\n}\n' >"${tree}/Packages/ItemLinks/Sources/ItemLinks/Store.swift"
check "a UserDefaults parameter that defaults to .standard in a package" "$(verdict "${tree}")" "Packages/ItemLinks/Sources/ItemLinks/Store.swift:2:"

case_tree defaults-standard-app
printf 'struct Root {\n    init(\n        defaults: UserDefaults? = .standard\n    ) {}\n}\n' >"${tree}/App/Root.swift"
check "an optional UserDefaults parameter that defaults to .standard in the app" "$(verdict "${tree}")" "App/Root.swift:3:"

case_tree defaults-passed
printf 'struct Root {\n    init(defaults: UserDefaults) {}\n}\nlet root = Root(defaults: .standard)\n' >"${tree}/App/Root.swift"
printf 'let defaults = UserDefaults(suiteName: "x") ?? .standard\n' >"${tree}/Packages/ItemLinks/Tests/ItemLinksTests/T.swift"
check "a store passed in, and .standard named elsewhere, is fine" "$(verdict "${tree}")" pass

case_tree available
printf 'func f() {\n    if #available(macOS 26, *) {}\n}\n' >"${tree}/Packages/BrowserShell/Tests/BrowserShellTests/T.swift"
check "#available in a test" "$(verdict "${tree}")" "BrowserShellTests/T.swift:2:"

case_tree build-output
mkdir -p "${tree}/Packages/ItemLinks/.build/checkouts/x"
printf 'if #available(macOS 26, *) {}\nlet s = URLSession.shared\n' >"${tree}/Packages/ItemLinks/.build/checkouts/x/X.swift"
check "build output is not searched" "$(verdict "${tree}")" pass

case_tree try-bang
printf 'func f() {\n    let x = try! g()\n}\n' >"${tree}/Packages/ItemLinks/Sources/ItemLinks/T.swift"
check "try! in a package's Sources" "$(verdict "${tree}")" "ItemLinks/T.swift:2:"

case_tree try-bang-test
printf 'func f() {\n    let x = try! g()\n}\n' >"${tree}/Packages/ItemLinks/Tests/ItemLinksTests/T.swift"
check "try! in a test" "$(verdict "${tree}")" "ItemLinksTests/T.swift:2:"

case_tree try-bang-comment
printf '// no try! here\nfunc f() {}\n' >"${tree}/Packages/ItemLinks/Tests/ItemLinksTests/T.swift"
check "try! in a comment is prose" "$(verdict "${tree}")" pass

# --- Package.swift settings ----------------------------------------------------------------------------------

for skip in v6 "${features[@]}"; do
  case_tree "missing-${skip}"
  manifest "${tree}/Packages/ItemLinks/Package.swift" ItemLinks "${skip}" BrowserCore
  wanted="${skip}"
  [[ "${skip}" == v6 ]] && wanted=".swiftLanguageMode(.v6)"
  verdict_text="$(verdict "${tree}")"
  check "a test target lacking ${wanted}" "${verdict_text}" "Packages/ItemLinks/Package.swift:"
  check "  names the target and the setting" "${verdict_text}" "target \"ItemLinksTests\" lacks"
  check "  and the setting itself" "${verdict_text}" "${wanted}"
done

case_tree missing-all
sed -i.bak '/enableUpcomingFeature/d' "${tree}/Packages/ItemLinks/Package.swift"
rm "${tree}/Packages/ItemLinks/Package.swift.bak"
check "a target with no upcoming features at all" "$(verdict "${tree}")" "target \"ItemLinks\" lacks"

# --- Dependencies between packages ---------------------------------------------------------------------------

case_tree dependency-feature
manifest "${tree}/Packages/BrowserShell/Package.swift" BrowserShell none BrowserCore BrowserDesign ItemLinks
check "a feature package depending on another" "$(verdict "${tree}")" "BrowserShell depends on ItemLinks"

case_tree dependency-design-core
manifest "${tree}/Packages/BrowserDesign/Package.swift" BrowserDesign none BrowserCore
check "BrowserDesign depending on BrowserCore" "$(verdict "${tree}")" "BrowserDesign depends on BrowserCore"

case_tree dependency-not-drawing
manifest "${tree}/Packages/ItemLinks/Package.swift" ItemLinks none BrowserCore BrowserDesign
check "a package that does not draw depending on BrowserDesign" "$(verdict "${tree}")" "ItemLinks depends on BrowserDesign"

case_tree dependency-app
manifest "${tree}/Packages/BrowserShell/Package.swift" BrowserShell none BrowserCore
sed -i.bak 's|"../BrowserCore"|"../../App"|' "${tree}/Packages/BrowserShell/Package.swift"
rm "${tree}/Packages/BrowserShell/Package.swift.bak"
check "a package depending on the app's folder" "$(verdict "${tree}")" "BrowserShell depends on App"

case_tree dependency-live-screens
manifest "${tree}/Packages/LiveScreens/Package.swift" LiveScreens none BrowserCore BrowserDesign BrowserShell ItemEditor MarfaConnection
check "LiveScreens may use the screens and the connection" "$(verdict "${tree}")" pass

case_tree dependency-not-live-screens
manifest "${tree}/Packages/MarfaConnection/Package.swift" MarfaConnection none BrowserCore BrowserShell
check "only LiveScreens may use BrowserShell" "$(verdict "${tree}")" "MarfaConnection depends on BrowserShell"

case_tree dependency-test-support
manifest "${tree}/Packages/ItemLinks/Package.swift" ItemLinks none BrowserCore TestSupport
check "any package may list TestSupport" "$(verdict "${tree}")" pass

case_tree dependency-test-support-product
manifest "${tree}/Packages/ItemLinks/Package.swift" ItemLinks none BrowserCore TestSupport
sed -i.bak 's/name: "ItemLinks",/name: "ItemLinks", dependencies: ["TestSupport"],/' "${tree}/Packages/ItemLinks/Package.swift"
rm "${tree}/Packages/ItemLinks/Package.swift.bak"
check "a product target using TestSupport" "$(verdict "${tree}")" "target \"ItemLinks\" depends on TestSupport"

# --- The size of the guidance files --------------------------------------------------------------------------

case_tree guidance-nested-at-limit
root_size="$(wc -c <"${tree}/AGENTS.md" | tr -d '[:space:]')"
bytes "${tree}/Packages/ItemLinks/AGENTS.md" $((32768 - root_size))
ln -s AGENTS.md "${tree}/Packages/ItemLinks/CLAUDE.md"
check "a nested file that with the root file makes 32768 bytes" "$(verdict "${tree}")" pass

case_tree guidance-nested-over
root_size="$(wc -c <"${tree}/AGENTS.md" | tr -d '[:space:]')"
bytes "${tree}/Packages/ItemLinks/AGENTS.md" $((32769 - root_size))
ln -s AGENTS.md "${tree}/Packages/ItemLinks/CLAUDE.md"
verdict_text="$(verdict "${tree}")"
check "a nested file that with the root file is over 32768 bytes" "${verdict_text}" "Packages/ItemLinks/AGENTS.md: 32769 bytes with the AGENTS.md files above it"
check "  the failure names every file in the chain" "${verdict_text}" "Packages/ItemLinks/AGENTS.md ($((32769 - root_size))) + AGENTS.md (${root_size})"

case_tree guidance-chain-three-deep
root_size="$(wc -c <"${tree}/AGENTS.md" | tr -d '[:space:]')"
mkdir -p "${tree}/Packages/ItemLinks/Sources/Deep"
bytes "${tree}/Packages/ItemLinks/AGENTS.md" 20000
bytes "${tree}/Packages/ItemLinks/Sources/Deep/AGENTS.md" 12800
ln -s AGENTS.md "${tree}/Packages/ItemLinks/CLAUDE.md"
ln -s AGENTS.md "${tree}/Packages/ItemLinks/Sources/Deep/CLAUDE.md"
verdict_text="$(verdict "${tree}")"
check "a folder two levels down adds every AGENTS.md above it" "${verdict_text}" "Packages/ItemLinks/Sources/Deep/AGENTS.md: $((12800 + 20000 + root_size)) bytes"
check "  the file above it, within its own chain, is not reported" "$(grep -c 'check-rules.sh: Packages/ItemLinks/AGENTS.md' <<<"${verdict_text}" || true)" 0

case_tree guidance-claude-over
bytes "${tree}/Packages/ItemLinks/CLAUDE.md" 32769
check "a CLAUDE.md over 32768 bytes" "$(verdict "${tree}")" "Packages/ItemLinks/CLAUDE.md: 32769 bytes"

case_tree guidance-no-symlink
echo '# Links' >"${tree}/Packages/ItemLinks/AGENTS.md"
check "a nested AGENTS.md with no CLAUDE.md" "$(verdict "${tree}")" "Packages/ItemLinks/AGENTS.md: has no Packages/ItemLinks/CLAUDE.md symlink"

case_tree guidance-copy-not-symlink
echo '# Links' >"${tree}/Packages/ItemLinks/AGENTS.md"
echo '# Links' >"${tree}/Packages/ItemLinks/CLAUDE.md"
check "a CLAUDE.md that is a copy, not a symlink" "$(verdict "${tree}")" "Packages/ItemLinks/AGENTS.md: has no"

case_tree guidance-symlink-elsewhere
echo '# Links' >"${tree}/Packages/ItemLinks/AGENTS.md"
echo '# Other' >"${tree}/Packages/ItemLinks/OTHER.md"
ln -s OTHER.md "${tree}/Packages/ItemLinks/CLAUDE.md"
check "a CLAUDE.md that points elsewhere" "$(verdict "${tree}")" "Packages/ItemLinks/AGENTS.md: has no"

case_tree guidance-symlinked
echo '# Links' >"${tree}/Packages/ItemLinks/AGENTS.md"
ln -s AGENTS.md "${tree}/Packages/ItemLinks/CLAUDE.md"
check "a nested AGENTS.md with its CLAUDE.md symlink" "$(verdict "${tree}")" pass

case_tree guidance-root-at-limit
rm "${tree}/CLAUDE.md" "${tree}/AGENTS.md"
bytes "${tree}/AGENTS.md" 16384
ln -s AGENTS.md "${tree}/CLAUDE.md"
check "the root AGENTS.md at its held size, 16384 bytes" "$(verdict "${tree}")" pass

case_tree guidance-root-over
rm "${tree}/CLAUDE.md" "${tree}/AGENTS.md"
bytes "${tree}/AGENTS.md" 16385
ln -s AGENTS.md "${tree}/CLAUDE.md"
verdict_text="$(verdict "${tree}")"
check "the root AGENTS.md one byte over its held size" "${verdict_text}" "AGENTS.md: 16385 bytes"
check "  the symlink beside it is not counted twice" "$(grep -c 'CLAUDE.md' <<<"${verdict_text}" || true)" 0

case_tree guidance-worktree
mkdir -p "${tree}/.claude/worktrees/other"
bytes "${tree}/.claude/worktrees/other/AGENTS.md" 60000
check "a worktree's guidance file is not counted" "$(verdict "${tree}")" pass

case_tree guidance-everything
bytes "${tree}/Packages/ItemLinks/AGENTS.md" 40000
ln -s AGENTS.md "${tree}/Packages/ItemLinks/CLAUDE.md"
printf 'static let shared = 1\n' >"${tree}/App/S.swift"
verdict_text="$(verdict "${tree}")"
check "every failure is listed, not only the first (rules)" "${verdict_text}" "App/S.swift:1:"
check "every failure is listed, not only the first (size)" "${verdict_text}" "Packages/ItemLinks/AGENTS.md: 40008 bytes"

# --- review follow-ups: forms a first version missed --------------------------------------------------------------

case_tree shared-modifier
printf 'enum Store {\n    static nonisolated let shared = Store()\n}\n' >"${tree}/App/Store.swift"
check "static nonisolated let shared, with a modifier between" "$(verdict "${tree}")" "App/Store.swift:2:"

case_tree commented-setting
sed -i.bak 's|^\( *\)\.swiftLanguageMode(\.v6)|\1// .swiftLanguageMode(.v6)|' "${tree}/Packages/ItemLinks/Package.swift"
rm -f "${tree}/Packages/ItemLinks/Package.swift.bak"
check "a setting in a comment does not count" "$(verdict "${tree}")" ".swiftLanguageMode(.v6)"

case_tree package-split
perl -pi -e 's|\.package\(path: "\.\./BrowserCore"\),|.package(\n            path: "../BrowserCore"),|' "${tree}/Packages/ItemLinks/Package.swift"
check "a .package call split over lines" "$(verdict "${tree}")" "write this .package call on one line"

exit "${failed}"
