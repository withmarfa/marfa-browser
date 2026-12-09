#!/usr/bin/env bash
# Two rules of the Code Review Rules for `.github/workflows/`: every `uses:` is pinned by a 40-character commit SHA
# (a local `./` action excepted), and no workflow other than `pr-description.yml` runs when a description is edited.
# Every failure prints the file and line.
#
#   Scripts/check-workflows.sh [root]    # root defaults to the repository; the test points it at a scratch tree
set -euo pipefail

root="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
cd "${root}"

failed=0

report() {
  echo "check-workflows.sh: $1" >&2
  failed=1
}

for file in .github/workflows/*.yml .github/workflows/*.yaml .github/actions/*/action.yml .github/actions/*/action.yaml; do
  [[ -f "${file}" ]] || continue

  # A `uses:` key, as a step or a job, and not the word inside a `run:` script or a comment.
  while IFS= read -r hit; do
    [[ -n "${hit}" ]] || continue
    line="${hit%%:*}"
    value="$(printf '%s' "${hit#*:}" | sed -E "s/^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*//; s/[[:space:]]+#.*\$//; s/^[\"']//; s/[\"']\$//")"
    case "${value}" in ./*) continue ;; esac
    if ! [[ "${value}" =~ ^[^@[:space:]]+@[0-9a-f]{40}$ ]]; then
      report "${file}:${line}: \`uses: ${value}\` is not pinned by a 40-character commit SHA; pin it and name its tag in a comment"
    fi
  done < <(grep -nE '^[[:space:]]*(-[[:space:]]+)?uses:' "${file}" || true)

  [[ "$(basename "${file}")" == pr-description.yml || "${file}" == .github/actions/* ]] && continue

  # `edited` in the `on:` block, as `types: [edited]` or as a list item.
  while IFS= read -r hit; do
    [[ -n "${hit}" ]] || continue
    report "${file}:${hit%%:*}: only pr-description.yml may run on an edited description; take \`edited\` out of the triggers"
  done < <(awk '
    /^["'"'"']?on["'"'"']?:/ { inside = 1 }
    inside && /^[^[:space:]#-]/ && !/^["'"'"']?on["'"'"']?:/ { inside = 0 }
    inside {
      text = $0
      sub(/#.*/, "", text)
      if (text ~ /(^|[^[:alnum:]_-])edited([^[:alnum:]_-]|$)/) print NR ":" $0
    }
  ' "${file}")
done

exit "${failed}"
