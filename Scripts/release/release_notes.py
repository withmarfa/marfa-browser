#!/usr/bin/env python3
"""Writes a release's notes from the commits on main since the tag before it, listing only what a person notices.

    release_notes.py <previous tag, or empty for none> <revision> <output file> [tag]

When the release's tag is annotated and its message has a body after the subject line, that body is the notes as it
stands, for a release whose commit titles say something other than what shipped. Make such a tag with
`git tag -a vX.Y.Z --cleanup=whitespace -F <file>`, because git's default cleanup drops lines that start with `#`, which
are the notes' headings.

A first release, with no tag before it, has no changes to list: its notes are `first-release.md` beside this script,
which says what the app does.

The repository allows only squash merges, so each commit on main is one pull request, titled as a Conventional Commit. A
`feat` is listed under New, a `fix` under Fixed and a `perf` under Faster; every other type, and these types in a scope
only developers see (such as `release` or `ci`), is left out. Names of people and pull request numbers are left out too.
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

SUBJECT = re.compile(r"^(?P<type>[a-z]+)(?:\((?P<scope>[^)]*)\))?!?: (?P<text>.+?)(?: \(#\d+\))*$")
SECTIONS = {"feat": "New", "fix": "Fixed", "perf": "Faster"}
# Scopes whose changes reach no one who uses the app.
UNSEEN_SCOPES = {"build", "ci", "deps", "docs", "release", "test", "tests"}
NOTHING = "Small changes behind the scenes."
FIRST_RELEASE = Path(__file__).with_name("first-release.md")


def entry(subject: str) -> tuple[str, str] | None:
    """The section and the sentence a subject gives, or None for a change a person does not notice."""
    match = SUBJECT.match(subject.strip())
    if match is None or match["type"] not in SECTIONS:
        return None
    if (match["scope"] or "") in UNSEEN_SCOPES:
        return None
    text = match["text"].strip()
    return SECTIONS[match["type"]], text[:1].upper() + text[1:]


def notes(subjects: list[str]) -> str:
    """Markdown: a heading per section in the order New, Fixed, Faster, each with its sentences oldest first."""
    grouped: dict[str, list[str]] = {name: [] for name in SECTIONS.values()}
    for subject in subjects:
        found = entry(subject)
        if found and found[1] not in grouped[found[0]]:
            grouped[found[0]].append(found[1])
    parts = [f"### {name}\n" + "".join(f"- {line}\n" for line in lines) for name, lines in grouped.items() if lines]
    return "\n".join(parts) if parts else NOTHING + "\n"


def subjects_between(previous: str, revision: str) -> list[str]:
    """The subjects of the commits on the first-parent line from `previous` (exclusive) to `revision`, oldest first."""
    span = f"{previous}..{revision}" if previous else revision
    out = subprocess.run(
        ["git", "log", "--first-parent", "--reverse", "--format=%s", span],
        check=True, capture_output=True, text=True,
    ).stdout
    return [line for line in out.splitlines() if line.strip()]


def tag_body(tag: str) -> str | None:
    """The body of an annotated tag's message, after its subject line, or None for a lightweight tag or a subject alone."""
    out = subprocess.run(
        ["git", "for-each-ref", "--format=%(objecttype)%00%(contents:body)", f"refs/tags/{tag}"],
        check=True, capture_output=True, text=True,
    ).stdout
    kind, _, body = out.partition("\0")
    if kind != "tag" or not body.strip():
        return None
    return body.strip("\n") + "\n"


def main(argv: list[str]) -> int:
    if len(argv) not in (4, 5):
        print("usage: release_notes.py <previous tag, or empty> <revision> <output file> [tag]", file=sys.stderr)
        return 2
    previous, revision, output = argv[1:4]
    tag = argv[4] if len(argv) == 5 else ""
    try:
        text = tag_body(tag) if tag else None
        if text is None:
            text = FIRST_RELEASE.read_text(encoding="utf-8") if not previous else notes(subjects_between(previous, revision))
    except subprocess.CalledProcessError as error:
        print(f"::error::git failed: {error.stderr.strip()}", file=sys.stderr)
        return 1
    with open(output, "w", encoding="utf-8") as file:
        file.write(text)
    print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
