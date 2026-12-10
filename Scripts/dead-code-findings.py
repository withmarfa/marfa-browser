#!/usr/bin/env python3
"""Reads two Periphery reports and prints the findings; exits 1 when a clean package has one.

    dead-code-findings.py <clean,packages> <used.json> <production.json>

`used.json` counts every use, so what it lists nothing uses. `production.json` leaves the packages' own tests out, so its
`public` findings are declarations no production code outside the package uses.
"""

import collections
import json
import os
import re
import sys


def owner(location):
    match = re.search(r"/(Packages/[^/]+|App)/", location)
    return match.group(1).removeprefix("Packages/") if match else "other"


def in_tests(finding):
    """A test's own helpers are not production code, so a test target is not read for findings."""
    return "/Tests/" in finding["location"]


def serves_tests(finding):
    """`TestSupport` is `public` for the test targets, which the production run leaves out."""
    return owner(finding["location"]) == "TestSupport"


def describe(finding, reason):
    path, line, _ = finding["location"].rsplit(":", 2)
    path = os.path.relpath(path)
    return f"{path}:{line}: {finding['kind']} {finding['name']}: {reason}"


def main(clean_arg, used_file, production_file):
    clean = set(clean_arg.split(","))
    found = {}
    reasons = {
        "unused": "unused",
        "assignOnlyProperty": "only assigned, never read",
    }
    with open(used_file, encoding="utf-8") as handle:
        for finding in json.load(handle):
            hint = finding["hints"][0]
            # A test's use makes an ignore comment superfluous in this run, though the other run needs it.
            if hint != "superfluousIgnoreCommand" and not in_tests(finding):
                found[(finding["location"], finding["name"])] = (finding, reasons.get(hint, hint))
    with open(production_file, encoding="utf-8") as handle:
        for finding in json.load(handle):
            hint = finding["hints"][0]
            public = finding["accessibility"] in ("public", "open")
            if in_tests(finding) or serves_tests(finding):
                continue
            if hint == "redundantPublicAccessibility" or (hint == "unused" and public):
                found.setdefault(
                    (finding["location"], finding["name"]),
                    (finding, "public, but no production code outside its package uses it; make it internal"),
                )

    by_package = collections.defaultdict(list)
    for finding, reason in found.values():
        by_package[owner(finding["location"])].append(describe(finding, reason))

    failed = False
    for package in sorted(by_package):
        lines = sorted(by_package[package])
        is_clean = package in clean
        failed = failed or is_clean
        print(f"{package}: {len(lines)} finding{'s' if len(lines) != 1 else ''}" + (" (must be none)" if is_clean else ""))
        print("\n".join(f"  {line}" for line in lines))
    for package in sorted(clean - set(by_package)):
        print(f"{package}: clean")
    if failed:
        print("check-dead-code.sh: a clean package has findings; remove the code or make it internal", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:4]))
