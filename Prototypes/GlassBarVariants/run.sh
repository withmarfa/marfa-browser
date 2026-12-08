#!/bin/zsh
# Builds and opens the glass bar comparison. Pass --shoot <folder> to save a picture of each variant instead.
set -euo pipefail
here=${0:A:h}
cache=${AIC_CACHE:-$(ls -d /Volumes/*-cache(N) | head -1)}
out=${cache:-${TMPDIR:-/tmp}}/withmarfa/glass-bar-variants
swift build --disable-keychain --package-path "$here" --scratch-path "$out"
exec "$out/debug/GlassBarVariants" "$@"
