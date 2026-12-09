#!/usr/bin/env bash
# Fetches a published disk image from its appcast enclosure and holds it to that enclosure before anything reuses it.
#
#   fetch-download.sh <enclosure url> <length> <EdDSA signature> <output file>
#
# Checks that the address is in the DOWNLOADS_URL folder and is a name address.sh makes, that the bytes are the
# enclosure's length, that address.sh gives these bytes that same name, and that the signature is Sparkle's Ed25519
# signature of these bytes by SPARKLE_ED_PUBLIC_KEY. It prints the file's name, never the folder's address. The
# signature check needs OpenSSL 3 or later; OPENSSL names another binary.
set -euo pipefail

url="${1:?enclosure url}" length="${2:?length}" signature="${3:?signature}" out="${4:?output file}"
: "${DOWNLOADS_URL:?}" "${SPARKLE_ED_PUBLIC_KEY:?}"
openssl="${OPENSSL:-openssl}"
here=$(cd "$(dirname "$0")" && pwd)

fail() {
  echo "::error::$1"
  exit 1
}

case "$("$openssl" version 2>/dev/null)" in
  "OpenSSL "[3-9].* | "OpenSSL "[1-9][0-9].*) ;;
  *) fail "Checking an Ed25519 signature needs OpenSSL 3 or later as $openssl." ;;
esac
if [[ "$url" != "$DOWNLOADS_URL"* ]]; then fail "The enclosure is not in the downloads folder."; fi
name="${url#"$DOWNLOADS_URL"}"
if ! [[ "$name" =~ ^([A-Za-z0-9._-]+)-[0-9a-f]{16}\.dmg$ ]]; then fail "$name is not a disk image's published name."; fi
# The name the image had before address.sh named it, so address.sh can name these bytes again.
plain="${BASH_REMATCH[1]}.dmg"
if ! [[ "$length" =~ ^[1-9][0-9]*$ ]]; then fail "The enclosure's length $length is not a number of bytes."; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
file="$work/$plain"

curl --silent --show-error --fail --location --retry 5 --retry-all-errors --retry-delay 3 --output "$file" "$url"
size=$(wc -c <"$file" | tr -d ' ')
if [ "$size" != "$length" ]; then fail "$name is $size bytes, and its enclosure says $length."; fi
if [ "$(bash "$here/address.sh" "$file")" != "$name" ]; then fail "The bytes served as $name have another address."; fi

# The raw 32-byte key as DER: the SubjectPublicKeyInfo prefix for Ed25519, then the key.
{ printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'; printf '%s' "$SPARKLE_ED_PUBLIC_KEY" | "$openssl" base64 -d -A; } >"$work/key.der"
printf '%s' "$signature" | "$openssl" base64 -d -A >"$work/signature"
if [ "$(wc -c <"$work/key.der" | tr -d ' ')" != 44 ]; then fail "SPARKLE_ED_PUBLIC_KEY is not the base64 of 32 bytes."; fi
if [ "$(wc -c <"$work/signature" | tr -d ' ')" != 64 ]; then fail "The enclosure's signature is not the base64 of 64 bytes."; fi
if ! "$openssl" pkeyutl -verify -pubin -keyform DER -inkey "$work/key.der" -rawin -in "$file" \
  -sigfile "$work/signature" >/dev/null 2>"$work/openssl.err"; then
  cat "$work/openssl.err" >&2
  fail "The bytes of $name do not match the enclosure's signature by SPARKLE_ED_PUBLIC_KEY."
fi

mv "$file" "$out"
echo "$name is the enclosure's file: $size bytes, its own address, and signed by the app's key."
