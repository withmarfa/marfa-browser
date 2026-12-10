#!/usr/bin/env bash
# The Code Review Rules in AGENTS.md that a script can hold. `Scripts/lint.sh` runs it, on Linux and on the Mac, so it
# uses only the grep, sed, awk and find that GNU and BSD share. Every failure prints the file and line, and the run
# lists them all before it exits 1.
#
#   Scripts/check-rules.sh [root]    # root defaults to the repository; the test points it at a scratch tree
set -euo pipefail

root="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
cd "${root}"

failed=0

report() {
  echo "check-rules.sh: $1" >&2
  shift
  if (($#)); then
    printf '%s\n' "$@" >&2
  fi
  failed=1
}

# search <pattern> <dir>...: the Swift lines that match, as file:line:text, leaving out build output.
search() {
  local pattern="$1"
  shift
  local dirs=() dir
  for dir in "$@"; do
    [[ -d "${dir}" ]] && dirs+=("${dir}")
  done
  ((${#dirs[@]})) || return 0
  grep -rnE --include='*.swift' --exclude-dir=.build --exclude-dir=node_modules -e "${pattern}" "${dirs[@]}" || true
}

# Each package's Sources folder, and App/, which are the code that ships.
shipped=(App)
for dir in Packages/*/Sources; do
  [[ -d "${dir}" ]] && shipped+=("${dir}")
done

# --- A singleton, a global store or a second path to the server -------------------------------------------------

found="$(search 'static[^=:]*[[:space:]](let|var)[[:space:]]+shared([^[:alnum:]_]|$)' "${shipped[@]}")"
if [[ -n "${found}" ]]; then
  report "no singleton or global store: hold the value in an instance and pass it in from AppRoot:" "${found}"
fi

others=()
for dir in Packages/*; do
  [[ -d "${dir}" && "${dir}" != Packages/MarfaConnection ]] && others+=("${dir}")
done
found="$(search 'URLSession' App "${others[@]}")"
if [[ -n "${found}" ]]; then
  report "only Packages/MarfaConnection reaches the server, through marfa-swift; ask it instead of using URLSession:" "${found}"
fi

# --- One settings store, passed in --------------------------------------------------------------------------------

found="$(search 'UserDefaults\??[[:space:]]*=[[:space:]]*\.standard' "${shipped[@]}")"
if [[ -n "${found}" ]]; then
  report "no UserDefaults parameter defaults to .standard: pass the store AppRoot was given, so one list is read from one place:" "${found}"
fi

# --- Swift's own rules ------------------------------------------------------------------------------------------

found="$(search '#available' App Packages)"
if [[ -n "${found}" ]]; then
  report "no #available: the app is macOS 27 only:" "${found}"
fi

tested=("${shipped[@]}")
for dir in Packages/*/Tests; do
  [[ -d "${dir}" ]] && tested+=("${dir}")
done
found="$(search '(^|[^[:alnum:]_])try!' "${tested[@]}" | grep -vE '^[^:]*:[0-9]+:[[:space:]]*//' || true)"
if [[ -n "${found}" ]]; then
  report "no try!, tests included: make the helper throw, or use #require:" "${found}"
fi

# --- Every target and test target: Swift 6 and the three upcoming features of the app's concurrency settings -----

# The three in AGENTS.md "Rules for the code", which names the app's matching build settings in Config/Base.xcconfig.
features="NonisolatedNonsendingByDefault InferIsolatedConformances MemberImportVisibility"

# Prints one line per missing setting, as `line<TAB>target<TAB>what`. A target is a `.target(`, `.testTarget(`,
# `.executableTarget(` or `.macro(` call; its text runs until its parentheses close.
missing_settings() {
  awk -v features="${features}" '
    function strip(text) {
      gsub(/"[^"]*"/, "\"\"", text)
      sub(/\/\/.*/, "", text)
      return text
    }
    function count(text, char,    n, i) {
      n = 0
      for (i = 1; i <= length(text); i++) if (substr(text, i, 1) == char) n++
      return n
    }
    function finish(    n, names, i, name) {
      if (index(block, ".swiftLanguageMode(.v6)") == 0) print start "\t" target "\t.swiftLanguageMode(.v6)"
      n = split(features, names, " ")
      for (i = 1; i <= n; i++) {
        name = ".enableUpcomingFeature(\"" names[i] "\")"
        if (index(block, name) == 0) print start "\t" target "\t" name
      }
      open = 0
    }
    {
      line = $0
      if (!open && line ~ /^[[:space:]]*\.(target|testTarget|executableTarget|macro)\(/) {
        open = 1; depth = 0; block = ""; start = NR; target = "?"
      }
      if (open) {
        if (target == "?" && match(line, /name:[[:space:]]*"[^"]*"/)) {
          target = substr(line, RSTART, RLENGTH)
          sub(/^name:[[:space:]]*"/, "", target)
          sub(/"$/, "", target)
        }
        code = line
        sub(/\/\/.*/, "", code)
        block = block "\n" code
        text = strip(line)
        depth += count(text, "(") - count(text, ")")
        if (depth <= 0) finish()
      }
    }
  ' "$1"
}

for manifest in Packages/*/Package.swift; do
  [[ -f "${manifest}" ]] || continue
  while IFS="$(printf '\t')" read -r line target what; do
    report "${manifest}:${line}: target \"${target}\" lacks ${what}; every target and test target sets Swift 6 and the three upcoming features"
  done < <(missing_settings "${manifest}")
done

# --- A package depends only on what AGENTS.md allows -----------------------------------------------------------

# Every package may use BrowserCore, except BrowserCore and BrowserDesign, which depend on no package. A package that
# draws may use BrowserDesign. AppSettings may also use ItemLinks. LiveScreens, which holds tests only and draws the
# real screens from live data, may use the two feature packages it draws and the connection that feeds them. Every
# package may list TestSupport, the shared waits, gates and scratch settings, which depends on nothing; the check
# below allows it in a test target only.
allowed_dependency() {
  local package="$1" dependency="$2"
  case "${dependency}" in
    TestSupport)
      [[ "${package}" != TestSupport ]]
      ;;
    BrowserCore)
      case "${package}" in BrowserCore | BrowserDesign) return 1 ;; *) return 0 ;; esac
      ;;
    BrowserDesign)
      case "${package}" in AppSettings | BrowserShell | ItemEditor | OwnerPages | Setup | LiveScreens) return 0 ;; *) return 1 ;; esac
      ;;
    ItemLinks)
      [[ "${package}" == AppSettings ]]
      ;;
    BrowserShell | ItemEditor | MarfaConnection)
      [[ "${package}" == LiveScreens ]]
      ;;
    *) return 1 ;;
  esac
}

for manifest in Packages/*/Package.swift; do
  [[ -f "${manifest}" ]] || continue
  package="$(basename "$(dirname "${manifest}")")"
  while IFS= read -r hit; do
    [[ -n "${hit}" ]] || continue
    line="${hit%%:*}"
    dependency="$(printf '%s' "${hit#*:}" | sed -E 's/.*path:[[:space:]]*"([^"]*)".*/\1/' | sed -E 's|/+$||; s|.*/||')"
    if ! allowed_dependency "${package}" "${dependency}"; then
      report "${manifest}:${line}: ${package} depends on ${dependency}, which AGENTS.md does not allow; put the shared type in BrowserCore (the allowed list is in Scripts/check-rules.sh)"
    fi
  done < <(grep -nE '^[[:space:]]*\.package\([[:space:]]*path:' "${manifest}" || true)
  # The check above reads one line, so a `.package(` call must name its `url:` or `path:` on the line it opens.
  while IFS= read -r hit; do
    [[ -n "${hit}" ]] || continue
    report "${manifest}:${hit%%:*}: write this .package call on one line, starting with url: or path:, so the dependency check can read it"
  done < <(grep -nE '\.package\(' "${manifest}" | grep -vE '\.package\([[:space:]]*(url|path):' || true)
done

# --- Only a test target may use TestSupport ---------------------------------------------------------------------

# Prints `line<TAB>target` for each `.target(`, `.executableTarget(` or `.macro(` call that names TestSupport.
product_targets_using_test_support() {
  awk '
    function strip(text) {
      gsub(/"[^"]*"/, "\"\"", text)
      sub(/\/\/.*/, "", text)
      return text
    }
    function count(text, char,    n, i) {
      n = 0
      for (i = 1; i <= length(text); i++) if (substr(text, i, 1) == char) n++
      return n
    }
    {
      line = $0
      if (!open && line ~ /^[[:space:]]*\.(target|executableTarget|macro)\(/) {
        open = 1; depth = 0; target = "?"; start = NR
      }
      if (open) {
        if (target == "?" && match(line, /name:[[:space:]]*"[^"]*"/)) {
          target = substr(line, RSTART, RLENGTH)
          sub(/^name:[[:space:]]*"/, "", target)
          sub(/"$/, "", target)
        }
        code = line
        sub(/\/\/.*/, "", code)
        if (code ~ /TestSupport/) found[start] = target
        text = strip(line)
        depth += count(text, "(") - count(text, ")")
        if (depth <= 0) open = 0
      }
    }
    END { for (start in found) print start "\t" found[start] }
  ' "$1"
}

for manifest in Packages/*/Package.swift; do
  [[ -f "${manifest}" ]] || continue
  [[ "$(basename "$(dirname "${manifest}")")" == TestSupport ]] && continue
  while IFS="$(printf '\t')" read -r line target; do
    report "${manifest}:${line}: target \"${target}\" depends on TestSupport, which only a test target may use; it holds the waits and fakes the tests share"
  done < <(product_targets_using_test_support "${manifest}")
done

# --- The guidance files: their size, and a CLAUDE.md beside each AGENTS.md ---------------------------------------

# Codex joins the root AGENTS.md and every AGENTS.md on the path down to its working folder, and stops at 32 KiB in
# all. So the root file, which every session reads, is held at 16 KiB, and each nested file together with the AGENTS.md
# files above it at 32 KiB. Claude Code reads a nested AGENTS.md only through a CLAUDE.md beside it.
limit=32768
root_limit=16384

guidance="$(find . \( -name .git -o -name .build -o -name node_modules -o -path ./.claude/worktrees \) -prune -o \
  \( -name AGENTS.md -o -name CLAUDE.md \) -type f -print)"

while IFS= read -r file; do
  [[ -n "${file}" ]] || continue
  size="$(wc -c <"${file}" | tr -d '[:space:]')"
  if [[ "${file}" == ./AGENTS.md ]]; then
    if ((size > root_limit)); then
      report "AGENTS.md: ${size} bytes is over its ${root_limit}-byte limit; every Codex session reads it, so move detail to a file beside the code it governs"
    fi
  elif [[ "$(basename "${file}")" == CLAUDE.md ]]; then
    if ((size > limit)); then
      report "${file#./}: ${size} bytes is over its ${limit}-byte limit"
    fi
  else
    # A nested AGENTS.md: add the AGENTS.md of each folder above it, up to the root.
    total="${size}"
    chain="${file#./} (${size})"
    folder="$(dirname "${file}")"
    while [[ "${folder}" != . ]]; do
      folder="$(dirname "${folder}")"
      if [[ -f "${folder}/AGENTS.md" ]]; then
        above="$(wc -c <"${folder}/AGENTS.md" | tr -d '[:space:]')"
        total=$((total + above))
        name="${folder#./}/AGENTS.md"
        [[ "${folder}" == . ]] && name=AGENTS.md
        chain="${chain} + ${name} (${above})"
      fi
    done
    if ((total > limit)); then
      report "${file#./}: ${total} bytes with the AGENTS.md files above it is over Codex's ${limit}-byte limit, so it loses the end: ${chain}; move detail to a file beside the code it governs"
    fi
  fi
done <<<"${guidance}"

while IFS= read -r agents; do
  [[ -n "${agents}" ]] || continue
  claude="$(dirname "${agents}")/CLAUDE.md"
  if [[ ! -L "${claude}" || "$(readlink "${claude}")" != AGENTS.md ]]; then
    report "${agents#./}: has no ${claude#./} symlink to it; Claude Code reads a nested AGENTS.md only through one (run: ln -s AGENTS.md CLAUDE.md in its folder)"
  fi
done < <(find . \( -name .git -o -name .build -o -name node_modules -o -path ./.claude/worktrees \) -prune -o \
  -name AGENTS.md -type f -print)

exit "${failed}"
