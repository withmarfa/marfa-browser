#!/usr/bin/env bash
# Prints the address name a disk image is published under: its name with the start of its SHA-256 before the extension.
#
#   address.sh <disk image>      prints Marfa-Browser-1.2.3-3f2a9c41b7d0.dmg for Marfa-Browser-1.2.3.dmg
#
# The bucket serves a versioned disk image as immutable, so a rebuilt tag, whose bytes and Sparkle signature differ,
# must not reuse the old address. The same bytes always get the same address, so a rerun that rebuilds nothing new
# replaces nothing.
set -euo pipefail

file="${1:?disk image}"
hash=$( (shasum -a 256 "$file" 2>/dev/null || sha256sum "$file") | cut -d' ' -f1)
name=$(basename "$file")
echo "${name%.dmg}-${hash:0:16}.dmg"
