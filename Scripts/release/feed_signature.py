#!/usr/bin/env python3
"""Signs and checks a Sparkle appcast, in the format Sparkle 2.10.1's `sign_update` writes and its updater reads.

    feed_signature.py generate         prints a throwaway private key (the base64 of a 32-byte seed), then its public key
    feed_signature.py sign <feed>      signs the feed in place with SPARKLE_ED_PRIVATE_KEY
    feed_signature.py verify <feed>    checks the feed's signature against SPARKLE_ED_PUBLIC_KEY

The signature covers every byte before the last `<!-- sparkle-signatures:` comment, and that comment, appended after
the feed, holds the signature and the length it covers. This is `SPUExtractAppcastContent` in Sparkle's
`Sparkle/SPUExtractSignedFeed.m`, which the updater and `sign_update` share. Unlike `sign_update`, signing leaves the
feed's bytes as `appcast.py` wrote them: no warning comment is added and the XML is not read and written again, so the
bytes that are signed are the bytes that are uploaded.

The Ed25519 work is OpenSSL's (3 or later; OPENSSL names another binary). A key reaches it on standard input, never on
its command line or on disk, and is never printed.
"""

from __future__ import annotations

import base64
import binascii
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

PREFIX = b"<!-- sparkle-signatures:\n"
SUFFIX = b"-->"

# DER headers that make a raw 32-byte Ed25519 seed a PKCS#8 private key, and a raw public key a SubjectPublicKeyInfo.
PRIVATE_KEY_DER = bytes.fromhex("302e020100300506032b657004220420")
PUBLIC_KEY_DER = bytes.fromhex("302a300506032b6570032100")


class FeedSignatureError(ValueError):
    pass


def openssl() -> str:
    return os.environ.get("OPENSSL") or "openssl"


def openssl_problem() -> str | None:
    """None when OPENSSL is OpenSSL 3 or later, which signs with Ed25519, or why it cannot be used."""
    try:
        found = subprocess.run([openssl(), "version"], capture_output=True, text=True).stdout.strip()
    except OSError:
        found = ""
    match = re.match(r"OpenSSL (\d+)\.", found)
    if match is None or int(match.group(1)) < 3:
        return f"Ed25519 needs OpenSSL 3 or later as {openssl()}, which is {found or 'not found'}."
    return None


def _run(arguments: list[str], key: bytes) -> subprocess.CompletedProcess[bytes]:
    problem = openssl_problem()
    if problem is not None:
        raise FeedSignatureError(problem)
    return subprocess.run([openssl(), *arguments], input=key, capture_output=True)


def ed25519_public_key(seed: bytes) -> bytes:
    """The 32-byte public key of a 32-byte seed."""
    result = _run(["pkey", "-inform", "DER", "-in", "/dev/stdin", "-pubout", "-outform", "DER"], PRIVATE_KEY_DER + seed)
    if result.returncode != 0 or len(result.stdout) != len(PUBLIC_KEY_DER) + 32:
        raise FeedSignatureError("OpenSSL could not read the private key.")
    return result.stdout[len(PUBLIC_KEY_DER):]


def ed25519_sign(seed: bytes, message: bytes) -> bytes:
    """The 64-byte signature of a message."""
    if not message:
        raise FeedSignatureError("There is nothing to sign.")
    with tempfile.TemporaryDirectory() as work:
        content = Path(work) / "content"
        content.write_bytes(message)
        result = _run(
            ["pkeyutl", "-sign", "-rawin", "-keyform", "DER", "-inkey", "/dev/stdin", "-in", str(content)],
            PRIVATE_KEY_DER + seed,
        )
    if result.returncode != 0 or len(result.stdout) != 64:
        raise FeedSignatureError("OpenSSL could not sign with SPARKLE_ED_PRIVATE_KEY.")
    return result.stdout


def ed25519_verify(public: bytes, message: bytes, signature: bytes) -> bool:
    """Whether the signature is the public key's, on exactly these bytes."""
    if len(public) != 32 or len(signature) != 64:
        return False
    with tempfile.TemporaryDirectory() as work:
        content, signature_file = Path(work) / "content", Path(work) / "signature"
        content.write_bytes(message)
        signature_file.write_bytes(signature)
        result = _run(
            ["pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER", "-inkey", "/dev/stdin",
             "-in", str(content), "-sigfile", str(signature_file)],
            PUBLIC_KEY_DER + public,
        )
    return result.returncode == 0


def split(data: bytes) -> tuple[bytes, str | None, int | None]:
    """The feed without its signature block, the block's signature and the length it names, as Sparkle reads them."""
    start = data.rfind(PREFIX)
    if start == -1:
        return data, None, None
    end = data.find(SUFFIX, start + len(PREFIX))
    if end == -1:
        return data, None, None
    try:
        block = data[start + len(PREFIX):end].decode("utf-8")
    except UnicodeDecodeError:
        return data, None, None
    signature = length = None
    for line in block.splitlines():
        if line.startswith("edSignature:"):
            signature = line[len("edSignature:"):].strip()
        elif line.startswith("length:"):
            digits = line[len("length:"):].strip()
            length = int(digits) if digits.isascii() and digits.isdigit() else 0
    return data[:start], signature, length


def key_from(text: str, what: str) -> bytes:
    try:
        key = base64.b64decode(text.strip(), validate=True)
    except (binascii.Error, ValueError):
        key = b""
    if len(key) != 32:
        raise FeedSignatureError(f"{what} is not the base64 of 32 bytes.")
    return key


def sign(data: bytes, private_key: str) -> bytes:
    """The feed with a new signature block after its content, replacing any block it already carried."""
    content = split(data)[0]
    seed = key_from(private_key, "SPARKLE_ED_PRIVATE_KEY")
    signature = base64.b64encode(ed25519_sign(seed, content)).decode()
    return content + PREFIX + f"edSignature: {signature}\nlength: {len(content)}\n".encode() + SUFFIX + b"\n"


def verify(data: bytes, public_key: str) -> None:
    """Raises FeedSignatureError unless the feed carries a signature that its content and the public key make valid."""
    content, signature, length = split(data)
    public = key_from(public_key, "SPARKLE_ED_PUBLIC_KEY")
    if signature is None:
        raise FeedSignatureError("The feed has no signature.")
    try:
        raw = base64.b64decode(signature, validate=True)
    except (binascii.Error, ValueError):
        raw = b""
    if len(raw) != 64:
        raise FeedSignatureError("The feed's signature is not the base64 of 64 bytes.")
    if length != len(content):
        raise FeedSignatureError(f"The feed's signature names {length} bytes, and the feed holds {len(content)}.")
    if not ed25519_verify(public, content, raw):
        raise FeedSignatureError("The feed's signature is not valid for its content and SPARKLE_ED_PUBLIC_KEY.")


def main(argv: list[str]) -> int:
    command = argv[1] if len(argv) > 1 else ""
    try:
        if command == "generate" and len(argv) == 2:
            seed = os.urandom(32)
            public = ed25519_public_key(seed)
            print(base64.b64encode(seed).decode())
            print(base64.b64encode(public).decode())
        elif command == "sign" and len(argv) == 3:
            path = Path(argv[2])
            path.write_bytes(sign(path.read_bytes(), os.environ.get("SPARKLE_ED_PRIVATE_KEY", "")))
            print(f"Signed {path.name}.")
        elif command == "verify" and len(argv) == 3:
            verify(Path(argv[2]).read_bytes(), os.environ.get("SPARKLE_ED_PUBLIC_KEY", ""))
            print(f"{Path(argv[2]).name} carries a valid signature.")
        else:
            print("usage: feed_signature.py generate | sign <feed> | verify <feed>", file=sys.stderr)
            return 2
    except (FeedSignatureError, OSError) as error:
        print(f"::error::{error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
