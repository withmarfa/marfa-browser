#!/usr/bin/env python3
"""Writes the Lucide icons the design package draws item types with.

    Scripts/lucide-icons.py

Marfa accepts a type's icon as an Iconify ID such as `lucide:calendar-days`, checked against one pinned release of
`@iconify-json/lucide`. This script downloads that release from the npm registry, checks its integrity hash and writes
every icon Marfa accepts, with the aliases, to `Packages/BrowserDesign/Sources/BrowserDesign/Resources/lucide.json`.

VERSION and INTEGRITY below must match the `lucide` line of `scripts/icon-sets.txt` in withmarfa/marfa. To move to a new
release, copy that line's two values here, run the script and commit the result. Check Lucide's license at the same
time, and update `Lucide-LICENSE.txt` beside the icons if it changed.
"""

import base64
import hashlib
import io
import json
import pathlib
import sys
import tarfile
import urllib.request

VERSION = "1.2.153"
INTEGRITY = "sha512-fvb2SSbCxsj6CPUl2adKGWavwV90GvCd8zT/SnW0kd4Eg/Jc/ISQPbYuFjPFOiK7ohOgDWUMGeTIzxMDDMEoHQ=="
URL = f"https://registry.npmjs.org/@iconify-json/lucide/-/lucide-{VERSION}.tgz"
OUTPUT = (
    pathlib.Path(__file__).resolve().parent.parent
    / "Packages/BrowserDesign/Sources/BrowserDesign/Resources/lucide.json"
)


def main() -> int:
    with urllib.request.urlopen(URL, timeout=120) as response:
        archive = response.read()
    actual = "sha512-" + base64.b64encode(hashlib.sha512(archive).digest()).decode()
    if actual != INTEGRITY:
        print(f"lucide-icons.py: {URL} does not match its pinned integrity hash", file=sys.stderr)
        return 1

    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
        member = tar.extractfile("package/icons.json")
        if member is None:
            print("lucide-icons.py: the release holds no icons.json", file=sys.stderr)
            return 1
        release = json.load(member)

    if (release.get("width", 24), release.get("height", 24)) != (24, 24):
        print("lucide-icons.py: the release is not drawn on a 24 by 24 grid", file=sys.stderr)
        return 1

    # Marfa accepts the icons the release shows and the aliases that point at one of them.
    icons = {name: icon["body"] for name, icon in sorted(release["icons"].items()) if not icon.get("hidden")}
    aliases = {
        name: alias["parent"]
        for name, alias in sorted(release.get("aliases", {}).items())
        if alias["parent"] in icons and not alias.get("hidden")
    }

    OUTPUT.write_text(
        json.dumps({"version": VERSION, "icons": icons, "aliases": aliases}, separators=(",", ":"), sort_keys=True)
        + "\n"
    )
    print(f"Wrote {len(icons)} icons and {len(aliases)} aliases from @iconify-json/lucide {VERSION}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
