#!/usr/bin/env python3
"""Writes the Simple Icons brand marks the design package draws plugins' marks with.

    Scripts/simple-icons.py

Marfa accepts a plugin's mark and a source's mark as an Iconify ID such as `simple-icons:github`, checked against one
pinned release of `@iconify-json/simple-icons`. This script downloads that release from the npm registry, checks its
integrity hash and writes every icon Marfa accepts, with the aliases, to
`Packages/BrowserDesign/Sources/BrowserDesign/Resources/simple-icons.json`.

The icons are brand marks. Each is a trademark of its owner, and the icon set's license (CC0 1.0) waives no right in a
mark, so a mark is shown only as the identity of the service it belongs to.

VERSION and INTEGRITY below must match the `simple-icons` line of `scripts/icon-sets.txt` in withmarfa/marfa. To move to
a new release, copy that line's two values here, run the script and commit the result. Check the license at the same
time, and update `SimpleIcons-LICENSE.txt` beside the icons if it changed.
"""

import base64
import hashlib
import io
import json
import pathlib
import sys
import tarfile
import urllib.request

VERSION = "1.2.102"
INTEGRITY = "sha512-IwbAj1ZI6LBy+qU7sVYxB1wgbSSIDKjY9I0BnnpjfIdlqfXoYnBb80UvYA0WkodUFWfQyL4AjaKMg48fqX8sIw=="
URL = f"https://registry.npmjs.org/@iconify-json/simple-icons/-/simple-icons-{VERSION}.tgz"
OUTPUT = (
    pathlib.Path(__file__).resolve().parent.parent
    / "Packages/BrowserDesign/Sources/BrowserDesign/Resources/simple-icons.json"
)


def main() -> int:
    with urllib.request.urlopen(URL, timeout=120) as response:
        archive = response.read()
    actual = "sha512-" + base64.b64encode(hashlib.sha512(archive).digest()).decode()
    if actual != INTEGRITY:
        print(f"simple-icons.py: {URL} does not match its pinned integrity hash", file=sys.stderr)
        return 1

    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
        member = tar.extractfile("package/icons.json")
        if member is None:
            print("simple-icons.py: the release holds no icons.json", file=sys.stderr)
            return 1
        release = json.load(member)

    if (release.get("width", 24), release.get("height", 24)) != (24, 24):
        print("simple-icons.py: the release is not drawn on a 24 by 24 grid", file=sys.stderr)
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
    print(f"Wrote {len(icons)} icons and {len(aliases)} aliases from @iconify-json/simple-icons {VERSION}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
