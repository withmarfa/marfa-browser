"""Tests for version.py, appcast.py and release_notes.py. Run: python3 -m unittest discover -s Scripts/release"""

import base64
import datetime
import hashlib
import http.server
import io
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
import unittest.mock
import xml.etree.ElementTree as ET
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

import appcast
import check_profile
import full_ci
import feed_signature
import newest
import release_notes
import version

HERE = Path(__file__).parent
FIXTURES = HERE / "fixtures"
DOWNLOADS = "https://downloads.example.com/example-app/"


def find_openssl():
    """Why the signing tests cannot run here, or None. Linux CI has OpenSSL 3, so there they always run. A Mac's own
    `openssl` is LibreSSL, so a Mac uses Homebrew's when OPENSSL names none, and skips them when it has neither."""
    if sys.platform == "linux" or os.environ.get("OPENSSL"):
        return None
    for candidate in ("openssl", "/opt/homebrew/opt/openssl@3/bin/openssl", "/opt/homebrew/bin/openssl"):
        os.environ["OPENSSL"] = candidate
        if feed_signature.openssl_problem() is None:
            return None
    del os.environ["OPENSSL"]
    return "no OpenSSL 3 or later: set OPENSSL to run the signing tests"


OPENSSL_PROBLEM = find_openssl()
RELEASES = "https://github.com/example/example-app/releases"
NS = {"sparkle": appcast.SPARKLE}
PUBLISHED = datetime.datetime(2026, 11, 23, 12, 0, tzinfo=datetime.timezone.utc)


def add(feed, tag, notes="", signature="SIG==", length=123):
    release = version.parse(tag)
    name = f"ExampleApp-{tag.removeprefix('v')}.dmg"
    return appcast.build(feed, "Example App", release, DOWNLOADS, name, signature, length, notes, RELEASES, PUBLISHED)


def appcast_bytes(tree):
    buffer = io.BytesIO()
    tree.write(buffer, encoding="utf-8", xml_declaration=True)
    return buffer.getvalue()


def items(tree):
    return tree.getroot().find("channel").findall("item")


def builds(tree):
    return [appcast.item_build(item) for item in items(tree)]


def reparse(tree):
    """The feed as a reader gets it: written out and read back."""
    path = Path(tempfile.mkdtemp()) / "appcast.xml"
    tree.write(path, encoding="utf-8", xml_declaration=True)
    return ET.parse(path), path.read_text(encoding="utf-8")


class VersionTests(unittest.TestCase):
    def test_a_release_and_a_candidate_are_numbered_as_decided(self):
        self.assertEqual(version.parse("v0.0.59-rc1").build, 5901)
        self.assertEqual(version.parse("v0.0.59").build, 5999)
        self.assertEqual(version.parse("v1.2.3").build, 10_000_000 + 200_000 + 300 + 99)
        self.assertEqual(version.parse("v0.0.59-rc98").build, 5998)

    def test_a_candidate_sorts_below_its_release_and_above_the_release_before(self):
        self.assertLess(version.parse("v0.0.58").build, version.parse("v0.0.59-rc1").build)
        self.assertLess(version.parse("v0.0.59-rc2").build, version.parse("v0.0.59").build)
        self.assertLess(version.parse("v0.0.59").build, version.parse("v0.0.60-rc1").build)

    def test_the_version_drops_the_candidate_suffix(self):
        release = version.parse("v0.0.59-rc3")
        self.assertEqual((release.version, release.candidate, release.channel), ("0.0.59", True, "beta"))
        release = version.parse("v0.0.59")
        self.assertEqual((release.version, release.candidate, release.channel), ("0.0.59", False, "default"))

    def test_a_tag_that_is_not_a_version_is_refused(self):
        for tag in [
            "", "0.0.59", "v0.0", "v1", "v0.0.59.1", "v0.0.59-rc", "v0.0.59-rc0", "v0.0.59-rc01", "v0.0.59-beta1",
            "v0.0.059", "v0.0.59-rc1-x", "v0.0.59 ", " v0.0.59", "v0.0.59\n", "V0.0.59", "vx.y.z", "v0.0.-1",
        ]:
            with self.subTest(tag=tag), self.assertRaises(version.TagError):
                version.parse(tag)

    def test_version_zero_is_refused(self):
        for tag in ["v0.0.0", "v0.0.0-rc1"]:
            with self.subTest(tag=tag), self.assertRaisesRegex(version.TagError, "0.0.0"):
                version.parse(tag)

    def test_a_number_that_would_overflow_its_place_is_refused(self):
        for tag in ["v100.0.0", "v0.100.0", "v0.0.1000", "v0.0.1-rc99"]:
            with self.subTest(tag=tag), self.assertRaises(version.TagError):
                version.parse(tag)

    def test_the_command_prints_outputs_and_fails_on_a_bad_tag(self):
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(version.main(["version.py", "v0.0.59-rc1"]), 0)
        self.assertEqual(
            out.getvalue().splitlines(),
            ["tag=v0.0.59-rc1", "version=0.0.59", "build=5901", "candidate=true", "channel=beta"],
        )
        with redirect_stderr(io.StringIO()) as err:
            self.assertEqual(version.main(["version.py", "v0.0"]), 1)
        self.assertIn("::error::", err.getvalue())


class AppcastTests(unittest.TestCase):
    def test_a_new_feed_holds_the_release(self):
        tree = add(None, "v0.0.59", notes=(FIXTURES / "notes-generated.md").read_text())
        self.assertEqual(builds(tree), [5999])
        item = items(tree)[0]
        self.assertEqual(item.findtext("title"), "Example App 0.0.59")
        self.assertEqual(item.findtext("pubDate"), "Mon, 23 Nov 2026 12:00:00 GMT")
        self.assertEqual(item.findtext("sparkle:shortVersionString", namespaces=NS), "0.0.59")
        self.assertEqual(item.findtext("sparkle:minimumSystemVersion", namespaces=NS), "27.0.0")
        self.assertEqual(item.findtext("sparkle:fullReleaseNotesLink", namespaces=NS), RELEASES)
        self.assertIsNone(item.find("sparkle:channel", NS))
        enclosure = item.find("enclosure")
        self.assertEqual(enclosure.get("url"), DOWNLOADS + "ExampleApp-0.0.59.dmg")
        self.assertEqual(enclosure.get("length"), "123")
        self.assertEqual(enclosure.get("type"), "application/octet-stream")
        self.assertEqual(enclosure.get(appcast.sparkle("edSignature")), "SIG==")

    def test_the_written_feed_uses_the_sparkle_prefix_and_reads_back(self):
        tree, text = reparse(add(None, "v0.0.59"))
        self.assertIn("<sparkle:version>5999</sparkle:version>", text)
        self.assertIn('sparkle:edSignature="SIG=="', text)
        self.assertEqual(builds(tree), [5999])

    def test_a_release_goes_in_front_of_an_existing_feed_and_keeps_its_items(self):
        feed = ET.parse(FIXTURES / "feed-existing.xml")
        tree = add(feed, "v0.0.59")
        self.assertEqual(builds(tree), [5999, 5899, 5801])
        old = items(tree)[1].find("enclosure")
        self.assertEqual(old.get(appcast.sparkle("edSignature")), "OLD58==")
        self.assertEqual(items(tree)[1].findtext("description"), "<p>Older notes.</p>")

    def test_a_candidate_is_in_the_beta_channel_and_a_release_is_in_none(self):
        feed = ET.parse(FIXTURES / "feed-existing.xml")
        tree = add(feed, "v0.0.59-rc1")
        newest = items(tree)[0]
        self.assertEqual(appcast.item_build(newest), 5901)
        self.assertEqual(newest.findtext("sparkle:channel", namespaces=NS), "beta")
        self.assertEqual([appcast.item_channel(item) for item in items(tree)], ["beta", "", "beta"])
        self.assertEqual(newest.find("enclosure").get("url"), DOWNLOADS + "ExampleApp-0.0.59-rc1.dmg")
        self.assertEqual(newest.findtext("sparkle:shortVersionString", namespaces=NS), "0.0.59")

    def test_a_rebuilt_tag_replaces_its_item(self):
        first = add(ET.parse(FIXTURES / "feed-existing.xml"), "v0.0.59", signature="FIRST==", length=1)
        again, _ = reparse(first)
        tree = add(again, "v0.0.59", signature="SECOND==", length=2)
        self.assertEqual(builds(tree), [5999, 5899, 5801])
        enclosure = items(tree)[0].find("enclosure")
        self.assertEqual(enclosure.get(appcast.sparkle("edSignature")), "SECOND==")
        self.assertEqual(enclosure.get("length"), "2")

    def test_a_rebuilt_old_tag_keeps_the_feed_in_order(self):
        feed = add(ET.parse(FIXTURES / "feed-existing.xml"), "v0.0.59")
        tree = add(feed, "v0.0.58", signature="REBUILT==")
        self.assertEqual(builds(tree), [5999, 5899, 5801])
        self.assertEqual(items(tree)[1].find("enclosure").get(appcast.sparkle("edSignature")), "REBUILT==")

    def test_each_channel_keeps_its_newest_ten(self):
        tree = None
        for patch in range(1, 13):
            tree = add(tree, f"v0.0.{patch}")
            tree = add(tree, f"v0.0.{patch}-rc1")
        releases = [appcast.item_build(item) for item in items(tree) if appcast.item_channel(item) == ""]
        candidates = [appcast.item_build(item) for item in items(tree) if appcast.item_channel(item) == "beta"]
        self.assertEqual(releases, [patch * 100 + 99 for patch in range(12, 2, -1)])
        self.assertEqual(candidates, [patch * 100 + 1 for patch in range(12, 2, -1)])
        self.assertEqual(len(items(tree)), 20)

    def test_a_flood_of_candidates_never_pushes_a_release_out(self):
        tree = add(None, "v0.0.1")
        for number in range(1, 15):
            tree = add(tree, f"v0.0.2-rc{number}")
        self.assertIn(199, builds(tree))
        self.assertEqual(sum(1 for item in items(tree) if appcast.item_channel(item) == "beta"), 10)

    def test_notes_with_markup_characters_are_escaped_and_read_back_whole(self):
        notes = (FIXTURES / "notes-hostile.md").read_text()
        tree, text = reparse(add(None, "v0.0.59", notes=notes))
        self.assertNotIn("<script>", text)
        self.assertNotIn("<b>", text)
        description = items(tree)[0].findtext("description")
        self.assertNotIn("<script", description)
        self.assertIn("&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; &amp; friends", description)
        self.assertIn("a &lt; b &amp;&amp; c &gt; d", description)
        self.assertIn("&quot;quotes&quot;", description)
        self.assertIn("]]&gt; not a CDATA end &amp; &lt;b&gt;not bold&lt;/b&gt;", description)
        self.assertIn('<a href="https://example.com/?a=1&amp;b=2">https://example.com/?a=1&amp;b=2</a>', description)
        # What a reader sees in the item's HTML is only the tags this script writes.
        tags = {part.split(">")[0].split(" ")[0] for part in description.split("<")[1:]}
        self.assertLessEqual(tags, {"h3", "/h3", "ul", "/ul", "li", "/li", "p", "/p", "a", "/a", "br"})

    def test_generated_notes_become_a_heading_a_list_and_links(self):
        notes = (FIXTURES / "notes-generated.md").read_text()
        description = appcast.notes_to_html(notes)
        self.assertNotIn("Release notes generated", description)
        self.assertTrue(description.startswith("<h3>What&#x27;s Changed</h3><ul><li>feat(settings): add Updates by @aicayzer in "))
        self.assertIn("<strong>caret</strong>", description)
        self.assertIn('<a href="https://github.com/example/example-app/pull/511">', description)
        self.assertEqual(description.count("<li>"), 2)
        self.assertTrue(description.endswith("</a></p>"))
        self.assertIn("<p><strong>Full Changelog</strong>: <a ", description)

    def test_an_empty_note_gives_an_empty_description(self):
        self.assertEqual(appcast.notes_to_html(""), "")

    def test_the_command_reads_a_feed_that_does_not_exist_as_a_new_feed(self):
        folder = Path(tempfile.mkdtemp())
        notes = FIXTURES / "notes-generated.md"
        out = folder / "appcast.xml"
        args = [
            "appcast.py", "--feed", str(folder / "missing.xml"), "--out", str(out), "--tag", "v0.0.59-rc2",
            "--downloads-url", DOWNLOADS, "--app-name", "Example App", "--file-name", "ExampleApp-0.0.59-rc2.dmg",
            "--signature", "SIG==", "--length", "42", "--notes", str(notes),
            "--releases-url", RELEASES, "--date", "2026-11-23T12:00:00+00:00",
        ]
        self.assertEqual(appcast.main(args), 0)
        tree = ET.parse(out)
        self.assertEqual(builds(tree), [5902])
        self.assertEqual(items(tree)[0].find("enclosure").get("url"), DOWNLOADS + "ExampleApp-0.0.59-rc2.dmg")

    def test_the_command_refuses_a_bad_tag_and_a_feed_that_is_not_xml(self):
        folder = Path(tempfile.mkdtemp())
        common = [
            "--out", str(folder / "out.xml"), "--downloads-url", DOWNLOADS, "--app-name", "Example App",
            "--file-name", "ExampleApp.dmg", "--signature", "S", "--length", "1", "--releases-url", RELEASES,
        ]
        with redirect_stderr(io.StringIO()):
            self.assertEqual(appcast.main(["appcast.py", "--tag", "v0.0", *common]), 1)
            broken = folder / "broken.xml"
            broken.write_text("<rss><channel>")
            self.assertEqual(appcast.main(["appcast.py", "--tag", "v0.0.59", "--feed", str(broken), *common]), 1)
        self.assertFalse((folder / "out.xml").exists())


class NewestReleaseTests(unittest.TestCase):
    """The stable download is the newest release's: rerunning an old tag must not replace it."""

    def feed(self):
        return ET.parse(FIXTURES / "feed-existing.xml")

    def test_a_tag_newer_than_the_feed_may_replace_the_stable_download(self):
        self.assertTrue(newest.is_newest(self.feed(), version.parse("v0.0.59")))

    def test_the_newest_release_rerun_may_replace_it(self):
        self.assertTrue(newest.is_newest(self.feed(), version.parse("v0.0.58")))

    def test_an_older_release_rerun_may_not(self):
        self.assertFalse(newest.is_newest(self.feed(), version.parse("v0.0.57")))

    def test_a_candidate_is_judged_by_the_releases_only(self):
        self.assertFalse(newest.is_newest(self.feed(), version.parse("v0.0.57-rc1")))
        self.assertTrue(newest.is_newest(self.feed(), version.parse("v0.0.59-rc1")))

    def test_no_feed_yet_means_the_first_release_is_the_newest(self):
        self.assertTrue(newest.is_newest(None, version.parse("v0.0.1")))

    def test_the_command_prints_the_answer(self):
        for tag, want in [("v0.0.59", "true"), ("v0.0.57", "false")]:
            with self.subTest(tag=tag):
                out = io.StringIO()
                with redirect_stdout(out):
                    self.assertEqual(newest.main(["newest.py", str(FIXTURES / "feed-existing.xml"), tag]), 0)
                self.assertEqual(out.getvalue().strip(), want)
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(newest.main(["newest.py", str(FIXTURES / "missing.xml"), "v0.0.1"]), 0)
        self.assertEqual(out.getvalue().strip(), "true")

    def test_the_command_refuses_a_bad_tag(self):
        with redirect_stderr(io.StringIO()):
            self.assertEqual(newest.main(["newest.py", str(FIXTURES / "feed-existing.xml"), "v0.0"]), 1)


GROUP = "ABCDE12345.com.example.test"


class ProfileTests(unittest.TestCase):
    """What fetch-profile.sh holds a provisioning profile to."""

    TEAM = "ABCDE12345"
    BUNDLE = "com.example.test"

    def profile(self, groups=(GROUP,), team=None, identifier=None):
        team = team or self.TEAM
        return {
            "TeamIdentifier": [team],
            "Entitlements": {
                "com.apple.application-identifier": identifier or f"{team}.{self.BUNDLE}",
                "keychain-access-groups": list(groups),
            },
        }

    def check(self, profile, group=GROUP):
        return check_profile.problems(profile, self.BUNDLE, self.TEAM, group)

    def test_a_profile_that_names_the_group_passes(self):
        self.assertEqual(self.check(self.profile()), [])

    def test_this_teams_wildcard_covers_the_group(self):
        self.assertEqual(self.check(self.profile(groups=[f"{self.TEAM}.*"])), [])
        self.assertEqual(self.check(self.profile(groups=[f"{self.TEAM}.com.example.*"])), [])

    def test_another_teams_wildcard_does_not(self):
        self.assertTrue(self.check(self.profile(groups=["ZZZZZ99999.*"])))
        self.assertTrue(self.check(self.profile(groups=["*"])))

    def test_a_wildcard_that_does_not_reach_the_group_does_not_cover_it(self):
        self.assertTrue(self.check(self.profile(groups=[f"{self.TEAM}.com.other.*"])))

    def test_the_group_is_compared_as_text_and_not_as_a_pattern(self):
        # A dot in the group is not "any character", and the group's own punctuation is not a pattern.
        self.assertTrue(self.check(self.profile(groups=["ABCDE12345.com-example.test"])))
        self.assertTrue(self.check(self.profile(groups=["ABCDE12345.com.example.tes"])))
        self.assertEqual(
            check_profile.problems(self.profile(groups=["ABCDE12345.a+b(c"]), self.BUNDLE, self.TEAM, "ABCDE12345.a+b(c"), []
        )
        self.assertTrue(check_profile.problems(self.profile(groups=["ABCDE12345.aab"]), self.BUNDLE, self.TEAM, "ABCDE12345.a+b"))

    def test_a_group_of_another_team_is_refused_even_when_the_profile_names_it(self):
        group = "ZZZZZ99999.com.example.test"
        self.assertTrue(self.check(self.profile(groups=[group]), group=group))

    def test_a_profile_of_another_team_is_refused(self):
        self.assertTrue(self.check(self.profile(team="ZZZZZ99999")))

    def test_a_profile_for_another_app_or_a_wildcard_app_is_refused(self):
        self.assertTrue(self.check(self.profile(identifier=f"{self.TEAM}.com.example.other")))
        self.assertTrue(self.check(self.profile(identifier=f"{self.TEAM}.*")))
        self.assertTrue(self.check(self.profile(identifier=f"ZZZZZ99999.{self.BUNDLE}")))

    def test_without_a_group_only_the_team_and_the_app_are_checked(self):
        self.assertEqual(self.check(self.profile(groups=[]), group=None), [])

    def test_the_command_prints_each_problem_and_exits_with_one(self):
        path = Path(tempfile.mkdtemp()) / "profile.plist"
        path.write_bytes(plistlib.dumps(self.profile(team="ZZZZZ99999")))
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(check_profile.main(["check_profile.py", str(path), self.BUNDLE, self.TEAM, GROUP]), 1)
        self.assertIn("::error::", out.getvalue())


@unittest.skipUnless(sys.platform == "darwin" and shutil.which("codesign"), "verify-app.sh reads a signed app, which needs macOS")
class VerifyAppTests(unittest.TestCase):
    """verify-app.sh run on a small app signed ad hoc, as the release's dry run signs one."""

    FEED = "https://downloads.example.invalid/app/"
    KEY = "A" * 43 + "="

    def setUp(self):
        self.directory = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.directory, ignore_errors=True)
        names = subprocess.run(["bash", str(HERE / "app-info.sh")], capture_output=True, text=True, check=True).stdout
        values = dict(line.split("=", 1) for line in names.splitlines())
        self.bundle_id = values["APP_BUNDLE_ID"]
        self.bridge_id = values["BRIDGE_BUNDLE_ID"]
        self.bridge_version = values["BRIDGE_VERSION"]
        self.product = values["APP_PRODUCT"]
        self.display_name = values["APP_DISPLAY_NAME"]

    HELPER_ENTITLEMENTS = {
        "com.apple.security.automation.apple-events": True,
        "com.apple.security.personal-information.calendars": True,
    }

    def make_helper(self, app, bundle_id=None, version=None, build=None, entitlements=None, profile=False):
        helper = app / "Contents/Helpers/Marfa Apple Bridge.app"
        (helper / "Contents/MacOS").mkdir(parents=True)
        shutil.copy("/usr/bin/true", helper / "Contents/MacOS/apple-bridge")
        info = {
            "CFBundleIdentifier": bundle_id or self.bridge_id, "CFBundleExecutable": "apple-bridge",
            "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version or self.bridge_version,
            "CFBundleVersion": build or self.bridge_version,
        }
        (helper / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        if profile:
            (helper / "Contents/embedded.provisionprofile").write_bytes(b"profile")
        file = self.directory / "helper.entitlements"
        file.write_bytes(plistlib.dumps(self.HELPER_ENTITLEMENTS if entitlements is None else entitlements))
        subprocess.run(["codesign", "--force", "--sign", "-", "--options", "runtime", "--entitlements", str(file), str(helper)],
                       capture_output=True, check=True)

    def make_app(self, group_in_plist="", entitlement_groups=None, public_key=None, profile=False, url_types=None,
                 name=None, display_name=None, resource_folders=(), helper=None):
        app = self.directory / f"{name or self.product}.app"
        shutil.rmtree(app, ignore_errors=True)
        (app / "Contents/MacOS").mkdir(parents=True)
        if helper is not False:
            self.make_helper(app, **(helper or {}))
        shutil.copy("/usr/bin/true", app / "Contents/MacOS/Test")
        info = {
            "CFBundleIdentifier": self.bundle_id, "CFBundleExecutable": "Test",
            "CFBundleDisplayName": display_name or self.display_name, "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "10200399",
            "SUVerifyUpdateBeforeExtraction": True, "SURequireSignedFeed": True, "SUEnableAutomaticChecks": True,
            "SUPublicEDKey": public_key or self.KEY, "SUFeedURL": self.FEED + "appcast.xml",
            "KeychainAccessGroup": group_in_plist,
            "CFBundleURLTypes": url_types if url_types is not None else [
                {"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": [self.bundle_id]},
                {"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": ["marfa"]},
            ],
        }
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        for folder in resource_folders:
            (app / "Contents/Resources" / folder).mkdir(parents=True)
            (app / "Contents/Resources" / folder / "Assets.car").write_bytes(b"icons")
        if profile:
            (app / "Contents/embedded.provisionprofile").write_bytes(b"profile")
        command = ["codesign", "--force", "--sign", "-", "--options", "runtime"]
        if entitlement_groups is not None:
            entitlements = self.directory / "entitlements.plist"
            entitlements.write_bytes(plistlib.dumps({"keychain-access-groups": entitlement_groups}))
            command += ["--entitlements", str(entitlements)]
        subprocess.run([*command, str(app)], capture_output=True, check=True)
        return app

    def verify(self, app, mode="adhoc", group=None, **environment):
        env = {key: value for key, value in os.environ.items() if key not in ("KEYCHAIN_ACCESS_GROUP", "SPARKLE_ED_PUBLIC_KEY")}
        if group:
            env["KEYCHAIN_ACCESS_GROUP"] = group
        if mode == "signed":
            env.update(APPLE_TEAM_ID="ABCDE12345", DOWNLOADS_URL=self.FEED, SPARKLE_ED_PUBLIC_KEY=self.KEY)
        env.update(environment)
        return subprocess.run(
            ["bash", str(HERE / "verify-app.sh"), str(app), "1.2.3", "10200399", mode],
            capture_output=True, text=True, env=env, check=False,
        )

    def test_an_app_with_no_group_and_none_set_passes(self):
        result = self.verify(self.make_app())
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_an_app_bundle_with_another_name_is_refused(self):
        result = self.verify(self.make_app(name="MarfaBrowser"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('The app is named "MarfaBrowser.app"', result.stdout)

    def test_an_app_carrying_an_unused_icon_bundle_is_refused(self):
        for folder in ("Marfa_MarfaIcons.bundle", "Marfa_MarfaBrandIcons.bundle"):
            with self.subTest(folder=folder):
                result = self.verify(self.make_app(resource_folders=[folder]))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"The app carries {folder}", result.stdout)

    def test_an_app_showing_another_name_is_refused(self):
        result = self.verify(self.make_app(display_name="Marfa Browser Debug"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("CFBundleDisplayName", result.stdout)

    def test_an_app_that_does_not_claim_the_marfa_scheme_is_refused(self):
        app = self.make_app(url_types=[{"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": [self.bundle_id]}])
        result = self.verify(app)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("CFBundleURLTypes:1:CFBundleURLSchemes:0", result.stdout)

    def test_a_scheme_without_the_editor_role_is_refused(self):
        app = self.make_app(url_types=[
            {"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": [self.bundle_id]},
            {"CFBundleTypeRole": "Viewer", "CFBundleURLSchemes": ["marfa"]},
        ])
        result = self.verify(app)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("CFBundleURLTypes:1:CFBundleTypeRole", result.stdout)

    def test_an_app_with_the_group_the_build_set_passes_ad_hoc_without_a_profile(self):
        app = self.make_app(group_in_plist=GROUP, entitlement_groups=[GROUP])
        result = self.verify(app, group=GROUP)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_a_group_the_app_names_but_the_build_did_not_set_is_refused(self):
        app = self.make_app(group_in_plist=GROUP, entitlement_groups=[GROUP])
        result = self.verify(app)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("KeychainAccessGroup in Info.plist is not the group the build set", result.stdout)

    def test_a_group_the_build_set_but_the_app_does_not_name_is_refused(self):
        app = self.make_app(entitlement_groups=[GROUP])
        result = self.verify(app, group=GROUP)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("KeychainAccessGroup in Info.plist is not the group the build set", result.stdout)

    def test_an_entitlement_naming_another_group_is_refused(self):
        app = self.make_app(group_in_plist=GROUP, entitlement_groups=["ABCDE12345.com.example.other"])
        result = self.verify(app, group=GROUP)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("entitlement is not exactly the group the build set", result.stdout)

    def test_an_entitlement_naming_more_than_the_group_is_refused(self):
        app = self.make_app(group_in_plist=GROUP, entitlement_groups=[GROUP, "ABCDE12345.com.example.other"])
        result = self.verify(app, group=GROUP)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("entitlement is not exactly the group the build set", result.stdout)

    def test_the_entitlement_without_a_group_set_is_refused(self):
        app = self.make_app(entitlement_groups=[GROUP])
        result = self.verify(app)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("the build set no group", result.stdout)

    def test_a_signed_app_with_a_group_needs_its_provisioning_profile(self):
        without = self.verify(self.make_app(group_in_plist=GROUP, entitlement_groups=[GROUP]), "signed", group=GROUP)
        self.assertIn("no embedded provisioning profile", without.stdout)
        with_profile = self.verify(
            self.make_app(group_in_plist=GROUP, entitlement_groups=[GROUP], profile=True), "signed", group=GROUP
        )
        self.assertNotIn("no embedded provisioning profile", with_profile.stdout)

    def test_a_signed_app_must_trust_the_release_key(self):
        other = "B" * 43 + "="
        result = self.verify(self.make_app(public_key=other), "signed")
        self.assertIn("SUPublicEDKey is not the release's public key", result.stdout)
        result = self.verify(self.make_app(), "signed")
        self.assertNotIn("SUPublicEDKey is not the release's public key", result.stdout)

    def test_an_ad_hoc_app_may_carry_any_key(self):
        result = self.verify(self.make_app(public_key="B" * 43 + "="))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_an_app_without_the_apple_bridge_helper_is_refused(self):
        result = self.verify(self.make_app(helper=False))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("carries no Contents/Helpers/Marfa Apple Bridge.app", result.stdout)

    def test_a_helper_that_is_not_the_bridges_own_is_refused(self):
        for helper, error in [
            ({"bundle_id": f"{self.bundle_id}.apple-bridge"}, "The helper's CFBundleIdentifier"),
            ({"version": "1.2.3"}, "The helper's CFBundleShortVersionString"),
            ({"build": "10200399"}, "The helper's CFBundleVersion"),
            ({"profile": True}, "The helper carries a provisioning profile"),
        ]:
            with self.subTest(error=error):
                result = self.verify(self.make_app(helper=helper))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(error, result.stdout)

    def test_a_helper_with_other_entitlements_is_refused(self):
        for entitlements in [
            {"com.apple.security.automation.apple-events": True},
            {**self.HELPER_ENTITLEMENTS, "com.apple.security.get-task-allow": True},
            {**self.HELPER_ENTITLEMENTS, "com.apple.security.personal-information.calendars": False},
        ]:
            with self.subTest(entitlements=entitlements):
                result = self.verify(self.make_app(helper={"entitlements": entitlements}))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("The helper's entitlements are not exactly", result.stdout)

    def test_a_signed_app_holds_its_helper_to_the_release_signature(self):
        result = self.verify(self.make_app(), "signed")
        self.assertIn("The helper is not signed by the release's team", result.stdout)


class ReleaseNotesTests(unittest.TestCase):
    def test_lists_what_a_person_notices_by_section_and_leaves_out_the_rest(self):
        subjects = [
            "ci: run the release build on main and skip unneeded UI-test builds (#535)",
            "fix(sign-in): ask for every app's data scope, which a first sign-in needs (#531)",
            "feat(settings): choose which app opens links (#534)",
            "fix(release): measure a file's size with wc, which works on linux (#528)",
            "chore(deps): move marfa-swift to v0.0.90 (#512)",
            "perf(views): a keystroke redraws only the page (#518)",
            "test: drop the busy-mac memory bound and wall clock (#488) (#515)",
            "docs(app): name Sparkle among what connects out",
            "fix(model)!: accept only a server address with no path (#524)",
        ]
        self.assertEqual(
            release_notes.notes(subjects),
            "### New\n- Choose which app opens links\n\n"
            "### Fixed\n- Ask for every app's data scope, which a first sign-in needs\n"
            "- Accept only a server address with no path\n\n"
            "### Faster\n- A keystroke redraws only the page\n",
        )

    def test_leaves_out_the_pull_request_numbers(self):
        text = release_notes.notes(["fix(editor): keep the caret in place (#512)", "fix: undo a merge (#488) (#515)"])
        self.assertEqual(text, "### Fixed\n- Keep the caret in place\n- Undo a merge\n")

    def test_says_so_when_nothing_a_person_notices_changed(self):
        self.assertEqual(release_notes.notes(["ci: lint", "chore: tidy", "Merge branch 'main'"]), release_notes.NOTHING + "\n")

    def test_a_repeated_subject_is_listed_once(self):
        text = release_notes.notes(["fix(app): one thing (#1)", "fix(app): one thing (#2)"])
        self.assertEqual(text.count("One thing"), 1)

    def test_a_full_release_reads_as_sections_with_no_numbers_names_or_internal_commits(self):
        text = release_notes.notes([
            "feat(shell): status popover with waiting and refused changes (#57)",
            "fix(lists): keep the selection when the list changes (#59)",
            "chore(deps): bump sparkle (#60)",
            "Merge pull request #61 from withmarfa/s321",
            "docs: describe the app",
        ])
        self.assertEqual(
            text,
            "### New\n- Status popover with waiting and refused changes\n\n### Fixed\n- Keep the selection when the list changes\n",
        )

    def test_the_notes_read_as_html_in_the_appcast(self):
        html_text = appcast.notes_to_html(release_notes.notes(["feat(app): add <b> & \"quotes\" (#9)"]))
        self.assertEqual(html_text, "<h3>New</h3><ul><li>Add &lt;b&gt; &amp; &quot;quotes&quot;</li></ul>")


    def tagged_repo(self, folder, message):
        """A repository with one feat commit and an annotated tag v1.0.0 whose message is `message`."""
        def git(*args):
            subprocess.run(
                ["git", "-c", "user.name=Test", "-c", "user.email=test@example.com", *args],
                cwd=folder, check=True, capture_output=True)
        git("init", "-q")
        git("commit", "-q", "--allow-empty", "-m", "feat(app): first (#1)")
        git("tag", "v0.9.0")
        git("commit", "-q", "--allow-empty", "-m", "feat(app): a title that says too much (#2)")
        git("tag", "-a", "v1.0.0", "--cleanup=whitespace", "-m", message)

    def notes_in(self, folder, tag):
        output = Path(folder) / "notes.md"
        cwd = os.getcwd()
        os.chdir(folder)
        try:
            with redirect_stdout(io.StringIO()):
                self.assertEqual(release_notes.main(["release_notes.py", "v0.9.0", "HEAD", str(output), tag]), 0)
        finally:
            os.chdir(cwd)
        return output.read_text()

    def test_a_tag_whose_message_has_a_body_gives_that_body_as_the_notes(self):
        body = "### New\n- Find items and commands in one palette.\n"
        with tempfile.TemporaryDirectory() as folder:
            self.tagged_repo(folder, "Example App 1.0.0\n\n" + body)
            self.assertEqual(self.notes_in(folder, "v1.0.0"), body)

    def test_a_tag_with_a_title_alone_gives_the_notes_from_the_commits(self):
        with tempfile.TemporaryDirectory() as folder:
            self.tagged_repo(folder, "Example App 1.0.0")
            self.assertEqual(self.notes_in(folder, "v1.0.0"), "### New\n- A title that says too much\n")

    def test_a_lightweight_tag_gives_the_notes_from_the_commits(self):
        with tempfile.TemporaryDirectory() as folder:
            self.tagged_repo(folder, "Example App 1.0.0\n\n### New\n- Ignored\n")
            subprocess.run(["git", "tag", "-f", "v1.0.0"], cwd=folder, check=True, capture_output=True)
            self.assertEqual(self.notes_in(folder, "v1.0.0"), "### New\n- A title that says too much\n")

    def test_a_first_release_says_what_the_app_does(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / "notes.md"
            with redirect_stdout(io.StringIO()):
                self.assertEqual(release_notes.main(["release_notes.py", "", "HEAD", str(output)]), 0)
            text = output.read_text()
        self.assertEqual(text, release_notes.FIRST_RELEASE.read_text())
        self.assertIn("### What you can do\n- ", text)
        html_text = appcast.notes_to_html(text)
        self.assertTrue(html_text.startswith("<p>The first release of Marfa Browser"))
        self.assertIn("<h3>What you can do</h3><ul><li>", html_text)


class PublishedAddressTests(unittest.TestCase):
    """A disk image's address is made from its bytes, and verify-public.sh asks for exactly that address."""

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder, True)

    def image(self, content, name="Example-App-1.2.3.dmg"):
        path = self.folder / name
        path.write_bytes(content)
        return path

    def run_script(self, script, *args, **environment):
        return subprocess.run(
            ["bash", str(HERE / script), *map(str, args)], capture_output=True, text=True, env={**os.environ, **environment},
        )

    def address(self, path):
        result = self.run_script("address.sh", path)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_the_address_is_the_name_with_the_start_of_the_hash(self):
        path = self.image(b"disk image")
        digest = hashlib.sha256(b"disk image").hexdigest()
        self.assertEqual(self.address(path), f"Example-App-1.2.3-{digest[:16]}.dmg")

    def test_the_same_bytes_keep_their_address_and_a_rebuild_gets_a_new_one(self):
        first = self.address(self.image(b"first build"))
        self.assertEqual(self.address(self.image(b"first build")), first)
        self.assertNotEqual(self.address(self.image(b"stapled again")), first)

    def test_signing_prints_the_address_of_the_bytes_it_signed(self):
        sign_update = self.folder / "sign_update"
        sign_update.write_text("#!/usr/bin/env bash\nif [ \"$1\" = --verify ]; then exit 0; fi\necho STUBSIGNATURE==\n")
        sign_update.chmod(0o755)
        path = self.image(b"signed bytes")
        result = self.run_script("sparkle-sign.sh", sign_update, path, SPARKLE_ED_PRIVATE_KEY="a-throwaway-value")
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = dict(line.split("=", 1) for line in result.stdout.splitlines())
        self.assertEqual(lines["signature"], "STUBSIGNATURE==")
        self.assertEqual(lines["length"], str(len(b"signed bytes")))
        self.assertEqual(lines["address"], self.address(path))
        self.assertNotIn("a-throwaway-value", result.stdout + result.stderr)

    def test_the_public_check_asks_for_the_address_it_is_given_with_no_query(self):
        served = self.image(b"served bytes", "served.dmg")
        uploaded = self.image(b"served bytes", "uploaded.dmg")
        ok = self.run_script("verify-public.sh", served.as_uri(), uploaded)
        self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
        self.assertIn(served.as_uri() + " ", ok.stdout)
        self.assertNotIn("?", ok.stdout)

    def test_the_public_check_fails_when_the_address_serves_an_older_file(self):
        served = self.image(b"the first build", "served.dmg")
        uploaded = self.image(b"the second build", "uploaded.dmg")
        result = self.run_script("verify-public.sh", served.as_uri(), uploaded)
        self.assertEqual(result.returncode, 1)
        self.assertIn("does not serve the file that was uploaded", result.stdout)

    def test_a_cache_that_answers_only_a_query_with_the_new_file_does_not_pass_the_check(self):
        old, new = b"the cached first build", b"the rebuilt second build"

        class Cache(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                body = new if "?" in self.path else old
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Cache)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        rebuilt = self.image(new, "rebuilt.dmg")
        result = self.run_script("verify-public.sh", f"http://127.0.0.1:{server.server_port}/Example-App-1.2.3.dmg", rebuilt)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("does not serve the file that was uploaded", result.stdout)


class MissingOpenSSLTests(unittest.TestCase):
    """Without OpenSSL 3, signing stops and says why, and leaves the feed as it was."""

    def test_signing_with_no_usable_openssl_fails_and_keeps_the_feed(self):
        folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, folder, True)
        path = folder / "appcast.xml"
        feed = appcast_bytes(add(None, "v0.1.7"))
        path.write_bytes(feed)
        environment = {**os.environ, "OPENSSL": str(folder / "no-openssl"), "SPARKLE_ED_PRIVATE_KEY": base64.b64encode(bytes(32)).decode()}
        result = subprocess.run([sys.executable, str(HERE / "feed_signature.py"), "sign", str(path)], capture_output=True, text=True, env=environment)
        self.assertEqual(result.returncode, 1)
        self.assertIn("needs OpenSSL 3 or later", result.stderr)
        self.assertEqual(path.read_bytes(), feed)


@unittest.skipIf(OPENSSL_PROBLEM, OPENSSL_PROBLEM or "")
class Ed25519Tests(unittest.TestCase):
    """OpenSSL, as feed_signature.py calls it, makes RFC 8032's own keys and signatures."""

    # RFC 8032 section 7.1, tests 2 and 3. Test 1 signs an empty message, which OpenSSL 3.0's pkeyutl cannot read.
    VECTORS = [
        (
            "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb",
            "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
            "72",
            "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00",
        ),
        (
            "c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7",
            "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025",
            "af82",
            "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a",
        ),
    ]

    def test_the_public_keys_and_signatures_are_the_rfcs(self):
        for seed, public, message, signature in self.VECTORS:
            self.assertEqual(feed_signature.ed25519_public_key(bytes.fromhex(seed)).hex(), public)
            self.assertEqual(feed_signature.ed25519_sign(bytes.fromhex(seed), bytes.fromhex(message)).hex(), signature)
            self.assertTrue(feed_signature.ed25519_verify(bytes.fromhex(public), bytes.fromhex(message), bytes.fromhex(signature)))

    def test_a_changed_message_signature_or_key_does_not_verify(self):
        seed, public, message, signature = (bytes.fromhex(part) for part in self.VECTORS[1])
        self.assertFalse(feed_signature.ed25519_verify(public, message + b"x", signature))
        self.assertFalse(feed_signature.ed25519_verify(public, message, signature[:-1] + bytes([signature[-1] ^ 1])))
        self.assertFalse(feed_signature.ed25519_verify(bytes.fromhex(self.VECTORS[0][1]), message, signature))
        self.assertFalse(feed_signature.ed25519_verify(public, message, signature[:63]))


@unittest.skipIf(OPENSSL_PROBLEM, OPENSSL_PROBLEM or "")
class FeedSignatureTests(unittest.TestCase):
    """The appcast carries a signature that a client holding the public key can check, and the checks refuse the rest."""

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder, True)
        seed = bytes(range(32))
        self.private = base64.b64encode(seed).decode()
        self.public = base64.b64encode(feed_signature.ed25519_public_key(seed)).decode()
        self.feed = appcast_bytes(add(None, "v0.1.7", notes="### Fixed\n- Something"))

    def run_script(self, *args, public=None, private=None):
        environment = {**os.environ, "SPARKLE_ED_PUBLIC_KEY": public or self.public, "SPARKLE_ED_PRIVATE_KEY": private or self.private}
        return subprocess.run([sys.executable, str(HERE / "feed_signature.py"), *map(str, args)], capture_output=True, text=True, env=environment)

    def signed(self, name="appcast.xml"):
        path = self.folder / name
        path.write_bytes(self.feed)
        result = self.run_script("sign", path)
        self.assertEqual(result.returncode, 0, result.stderr)
        return path

    def test_signing_keeps_the_feeds_bytes_and_adds_one_block_that_verifies(self):
        path = self.signed()
        data = path.read_bytes()
        self.assertTrue(data.startswith(self.feed))
        self.assertEqual(data.count(b"<!-- sparkle-signatures:\n"), 1)
        self.assertTrue(data.endswith(b"-->\n"))
        self.assertEqual(self.run_script("verify", path).returncode, 0)
        ET.fromstring(data)

    def test_a_feed_with_no_signature_fails(self):
        path = self.folder / "appcast.xml"
        path.write_bytes(self.feed)
        result = self.run_script("verify", path)
        self.assertEqual(result.returncode, 1)
        self.assertIn("has no signature", result.stderr)

    def test_a_feed_changed_after_signing_fails(self):
        path = self.signed()
        path.write_bytes(path.read_bytes().replace(b"Something", b"Anything!"))
        result = self.run_script("verify", path)
        self.assertEqual(result.returncode, 1)
        self.assertIn("not valid", result.stderr)

    def test_a_feed_signed_by_another_key_fails(self):
        path = self.signed()
        other = base64.b64encode(feed_signature.ed25519_public_key(bytes(32))).decode()
        result = self.run_script("verify", path, public=other)
        self.assertEqual(result.returncode, 1)
        self.assertIn("not valid", result.stderr)

    def test_a_signature_that_is_damaged_or_names_another_length_fails(self):
        path = self.signed()
        data = path.read_bytes()
        signature = data.split(b"edSignature: ")[1].split(b"\n")[0]
        damaged = signature[:-6] + (b"AAAA==" if not signature.endswith(b"AAAA==") else b"BBBB==")
        for broken in (data.replace(signature, damaged), data.replace(signature, b"not base64!"), data.replace(b"\nlength: ", b"\nlength: 1")):
            path.write_bytes(broken)
            self.assertEqual(self.run_script("verify", path).returncode, 1, broken[-200:])

    def test_a_block_with_no_end_is_not_a_signature(self):
        path = self.folder / "appcast.xml"
        path.write_bytes(self.feed + b"<!-- sparkle-signatures:\nedSignature: AAAA\n")
        self.assertEqual(self.run_script("verify", path).returncode, 1)

    def test_signing_again_replaces_the_block_and_a_changed_feed_signs_afresh(self):
        path = self.signed()
        path.write_bytes(path.read_bytes().replace(b"Something", b"Anything!"))
        self.assertEqual(self.run_script("sign", path).returncode, 0)
        self.assertEqual(path.read_bytes().count(b"sparkle-signatures"), 1)
        self.assertEqual(self.run_script("verify", path).returncode, 0)

    def test_a_feed_built_from_a_signed_live_feed_carries_no_old_signature(self):
        live = self.signed("live.xml")
        out = self.folder / "next.xml"
        status = appcast.main(
            ["appcast.py", "--feed", str(live), "--out", str(out), "--tag", "v0.1.8", "--downloads-url", DOWNLOADS,
             "--app-name", "Example App", "--file-name", "x.dmg", "--signature", "SIG==", "--length", "1", "--releases-url", RELEASES],
        )
        self.assertEqual(status, 0)
        self.assertNotIn(b"sparkle-signatures", out.read_bytes())
        self.assertEqual(self.run_script("verify", out).returncode, 1)

    def test_a_feed_withdrawn_from_a_signed_live_feed_carries_no_old_signature_until_signed_again(self):
        self.feed = appcast_bytes(add(add(None, "v0.1.7"), "v0.1.8"))
        live = self.signed("live.xml")
        out = self.folder / "next.xml"
        with redirect_stdout(io.StringIO()):
            status = appcast.main(["appcast.py", "--feed", str(live), "--out", str(out), "--withdraw", "v0.1.8"])
        self.assertEqual(status, 0)
        self.assertNotIn(b"sparkle-signatures", out.read_bytes())
        self.assertEqual(builds(ET.parse(out)), [100799])
        self.assertEqual(self.run_script("verify", out).returncode, 1)
        self.assertEqual(self.run_script("sign", out).returncode, 0)
        self.assertEqual(self.run_script("verify", out).returncode, 0)

    def test_a_key_that_is_not_32_bytes_is_refused_and_never_printed(self):
        path = self.folder / "appcast.xml"
        path.write_bytes(self.feed)
        result = self.run_script("sign", path, private="c2hvcnQ=")
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("c2hvcnQ=", result.stdout + result.stderr)
        self.assertEqual(path.read_bytes(), self.feed)

    def test_a_generated_pair_signs_and_verifies(self):
        result = self.run_script("generate")
        private, public = result.stdout.split()
        self.assertEqual(base64.b64encode(feed_signature.ed25519_public_key(base64.b64decode(private))).decode(), public)
        path = self.folder / "appcast.xml"
        path.write_bytes(self.feed)
        self.assertEqual(self.run_script("sign", path, private=private).returncode, 0)
        self.assertEqual(self.run_script("verify", path, public=public).returncode, 0)

    def test_the_public_check_fetches_the_feed_and_fails_on_an_unsigned_or_wrong_one(self):
        signed = self.signed()
        unsigned = self.folder / "unsigned.xml"
        unsigned.write_bytes(self.feed)
        environment = {**os.environ, "SPARKLE_ED_PUBLIC_KEY": self.public}

        def check(served, uploaded):
            return subprocess.run(
                ["bash", str(HERE / "verify-public.sh"), served.as_uri(), str(uploaded), "signed-feed"],
                capture_output=True, text=True, env=environment,
            )

        self.assertEqual(check(signed, signed).returncode, 0)
        unsigned_served = check(unsigned, unsigned)
        self.assertEqual(unsigned_served.returncode, 1)
        self.assertIn("has no signature", unsigned_served.stderr)
        self.assertIn("does not serve the file", check(unsigned, signed).stdout)

    @unittest.skipUnless(sys.platform == "darwin", "Sparkle's sign_update is a Mac program")
    def test_sparkles_own_tool_makes_and_accepts_the_same_signature(self):
        runner = os.environ.get("RUNNER_TEMP", "")
        found = [
            os.environ.get("SPARKLE_SIGN_UPDATE", ""),
            f"{runner}/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update",
            f"{runner}/derived/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update",
        ]
        sign_update = next((path for path in found if path and Path(path).is_file()), None)
        if sign_update is None:
            self.skipTest("no sign_update: set SPARKLE_SIGN_UPDATE to run this")
        key = self.folder / "key"
        key.write_text(self.private + "\n")
        ours = self.signed("ours.xml")
        theirs = self.folder / "theirs.xml"
        theirs.write_bytes(self.feed)
        sparkle = [sign_update, "--ed-key-file", str(key)]
        subprocess.run([*sparkle, "--disable-signing-warning", str(theirs)], check=True, capture_output=True)
        self.assertEqual(ours.read_bytes(), theirs.read_bytes())
        self.assertEqual(self.run_script("verify", theirs).returncode, 0)
        self.assertEqual(subprocess.run([sign_update, "--verify", "--ed-key-file", str(key), str(ours)], capture_output=True).returncode, 0)
        ours.write_bytes(ours.read_bytes().replace(b"Something", b"Anything!"))
        self.assertNotEqual(subprocess.run([sign_update, "--verify", "--ed-key-file", str(key), str(ours)], capture_output=True).returncode, 0)


def withdraw(tree, tag):
    release = version.parse(tag)
    return appcast.withdraw(tree, release), release


class WithdrawTests(unittest.TestCase):
    """appcast.py --withdraw takes one tag's item out and says where the stable download goes."""

    def feed(self, *tags):
        tree = None
        for tag in tags:
            tree = add(tree, tag)
        return reparse(tree)[0]

    def test_withdrawing_a_release_removes_its_item_and_keeps_the_rest_in_order(self):
        tree, _ = withdraw(self.feed("v0.0.57", "v0.0.58-rc1", "v0.0.58", "v0.0.59"), "v0.0.58")
        read, text = reparse(tree)
        self.assertEqual(builds(read), [5999, 5801, 5799])
        self.assertNotIn("0.0.58.dmg", text)
        self.assertIn('xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"', text)

    def test_withdrawing_the_only_item_leaves_a_feed_with_no_release(self):
        tree, release = withdraw(self.feed("v0.0.58"), "v0.0.58")
        read, _ = reparse(tree)
        self.assertEqual(builds(read), [])
        self.assertEqual(read.getroot().find("channel").findtext("title"), "Example App")
        self.assertEqual(
            appcast.stable_download(read, release),
            {"candidate": "false", "stable_url": "", "stable_length": "", "stable_signature": ""},
        )

    def test_a_tag_not_in_the_feed_is_refused(self):
        tree = self.feed("v0.0.57", "v0.0.58-rc1")
        for tag in ("v0.0.58", "v0.0.58-rc2"):
            with self.subTest(tag=tag), self.assertRaisesRegex(ValueError, f"no item for {tag}"):
                withdraw(tree, tag)
        self.assertEqual(builds(tree), [5801, 5799])

    def test_the_stable_download_moves_to_the_newest_release_left_and_skips_candidates(self):
        tree = None
        tree = add(tree, "v0.0.57", signature="SIG57==", length=57)
        tree = add(tree, "v0.0.58", signature="SIG58==", length=58)
        tree = add(tree, "v0.0.59-rc1", signature="SIG59RC==", length=591)
        tree = add(tree, "v0.0.59", signature="SIG59==", length=59)
        tree = add(tree, "v0.0.60-rc1", signature="SIG60RC==", length=601)
        tree, release = withdraw(reparse(tree)[0], "v0.0.59")
        self.assertEqual(
            appcast.stable_download(tree, release),
            {
                "candidate": "false",
                "stable_url": DOWNLOADS + "ExampleApp-0.0.58.dmg",
                "stable_length": "58",
                "stable_signature": "SIG58==",
            },
        )

    def test_withdrawing_an_older_release_leaves_the_stable_download_on_the_newest(self):
        tree, release = withdraw(self.feed("v0.0.57", "v0.0.58", "v0.0.59"), "v0.0.57")
        self.assertEqual(appcast.stable_download(tree, release)["stable_url"], DOWNLOADS + "ExampleApp-0.0.59.dmg")

    def test_withdrawing_a_candidate_leaves_the_stable_download_alone(self):
        tree, release = withdraw(self.feed("v0.0.58", "v0.0.59-rc1"), "v0.0.59-rc1")
        self.assertEqual(builds(tree), [5899])
        self.assertEqual(
            appcast.stable_download(tree, release),
            {"candidate": "true", "stable_url": "", "stable_length": "", "stable_signature": ""},
        )

    def run_command(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            try:
                code = appcast.main(["appcast.py", *map(str, args)])
            except SystemExit as exit:
                code = exit.code
        return code, out.getvalue(), err.getvalue()

    def test_the_command_writes_the_feed_and_prints_the_stable_download(self):
        folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, folder, True)
        out = folder / "appcast.xml"
        code, stdout, stderr = self.run_command("--feed", FIXTURES / "feed-existing.xml", "--out", out, "--withdraw", "v0.0.58-rc1")
        self.assertEqual(code, 0, stderr)
        self.assertEqual(builds(ET.parse(out)), [5899])
        self.assertEqual(stdout.splitlines(), ["candidate=true", "stable_url=", "stable_length=", "stable_signature="])

    def test_the_command_refuses_a_missing_tag_a_missing_feed_and_adding_arguments_and_writes_nothing(self):
        folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, folder, True)
        out = folder / "appcast.xml"
        feed = FIXTURES / "feed-existing.xml"
        for args, message in (
            (["--feed", feed, "--withdraw", "v0.0.57"], "no item for v0.0.57"),
            (["--feed", folder / "none.xml", "--withdraw", "v0.0.58"], "no published feed"),
            (["--withdraw", "v0.0.58"], "no published feed"),
            (["--feed", feed, "--withdraw", "0.0.58"], "not a version"),
            (["--feed", feed, "--withdraw", "v0.0.58", "--tag", "v0.0.58"], "--withdraw takes only"),
        ):
            with self.subTest(args=args):
                code, stdout, stderr = self.run_command(*args, "--out", out)
                self.assertNotEqual(code, 0)
                self.assertIn(message, stderr)
                self.assertEqual(stdout, "")
                self.assertFalse(out.exists())

    def test_adding_still_needs_every_argument_it_did(self):
        code, _, stderr = self.run_command("--out", "x.xml", "--tag", "v0.0.58")
        self.assertEqual(code, 2)
        self.assertIn("--downloads-url is required", stderr)


@unittest.skipIf(OPENSSL_PROBLEM, OPENSSL_PROBLEM or "")
class FetchDownloadTests(unittest.TestCase):
    """fetch-download.sh takes a published disk image only when it is its enclosure's file, signed by the app's key."""

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder, True)
        self.served = self.folder / "served"
        self.served.mkdir()
        self.downloads = self.served.as_uri() + "/"
        self.seed = bytes(range(32))
        self.public = base64.b64encode(feed_signature.ed25519_public_key(self.seed)).decode()

    def sign(self, content):
        return base64.b64encode(feed_signature.ed25519_sign(self.seed, content)).decode()

    def publish(self, content, name="Example-App-1.2.3"):
        published = f"{name}-{hashlib.sha256(content).hexdigest()[:16]}.dmg"
        (self.served / published).write_bytes(content)
        return self.downloads + published

    def fetch(self, url, length, signature, public=None):
        out = self.folder / "stable.dmg"
        result = subprocess.run(
            ["bash", str(HERE / "fetch-download.sh"), url, str(length), signature, out],
            capture_output=True, text=True,
            env={**os.environ, "DOWNLOADS_URL": self.downloads, "SPARKLE_ED_PUBLIC_KEY": public or self.public},
        )
        return result, out

    def test_the_enclosures_file_is_fetched(self):
        content = b"the release left"
        result, out = self.fetch(self.publish(content), len(content), self.sign(content))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(out.read_bytes(), content)
        self.assertNotIn(self.downloads, result.stdout)

    def test_a_signature_of_other_bytes_or_by_another_key_is_refused(self):
        content = b"the release left"
        url = self.publish(content)
        other = base64.b64encode(b"\x01" * 32).decode()
        for signature, public in ((self.sign(b"other bytes"), None), (self.sign(content), other)):
            with self.subTest(public=public):
                result, out = self.fetch(url, len(content), signature, public)
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("do not match the enclosure's signature", result.stdout)
                self.assertFalse(out.exists())

    def test_a_length_the_bytes_do_not_have_is_refused(self):
        content = b"the release left"
        result, out = self.fetch(self.publish(content), len(content) + 1, self.sign(content))
        self.assertEqual(result.returncode, 1)
        self.assertIn("and its enclosure says", result.stdout)
        self.assertFalse(out.exists())

    def test_bytes_served_at_another_files_address_are_refused(self):
        content = b"the release left"
        url = self.publish(content)
        (self.served / url.rsplit("/", 1)[1]).write_bytes(b"replaced bytes!!")
        result, out = self.fetch(url, 16, self.sign(b"replaced bytes!!"))
        self.assertEqual(result.returncode, 1)
        self.assertIn("have another address", result.stdout)
        self.assertFalse(out.exists())

    def test_an_enclosure_outside_the_downloads_folder_or_not_a_published_name_is_refused(self):
        content = b"the release left"
        signature = self.sign(content)
        for url, message in (
            ("https://elsewhere.example/Example-App-1.2.3-0123456789abcdef.dmg", "not in the downloads folder"),
            (self.downloads + "Example-App.dmg", "not a disk image's published name"),
        ):
            with self.subTest(url=url):
                result, _ = self.fetch(url, len(content), signature)
                self.assertEqual(result.returncode, 1)
                self.assertIn(message, result.stdout)


class WithdrawReleaseTests(unittest.TestCase):
    """withdraw-release.sh marks the GitHub release, through a stand-in for gh."""

    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder, True)
        bin_folder = self.folder / "bin"
        bin_folder.mkdir()
        gh = bin_folder / "gh"
        gh.write_text(
            "#!/usr/bin/env bash\n"
            'echo "$*" >> "$GH_LOG"\n'
            'if [ "$2" = view ]; then\n'
            '  if [ -n "$GH_FAIL" ]; then echo "$GH_FAIL" >&2; exit 1; fi\n'
            '  cat "$GH_BODY"; exit 0\n'
            "fi\n"
            'while [ $# -gt 0 ]; do if [ "$1" = --notes-file ]; then cp "$2" "$GH_BODY"; fi; shift; done\n'
        )
        gh.chmod(0o755)
        self.body = self.folder / "body"
        self.log = self.folder / "log"
        self.path = f"{bin_folder}:{os.environ['PATH']}"

    def run_script(self, fail="", command="mark"):
        return subprocess.run(
            ["bash", str(HERE / "withdraw-release.sh"), command, "v0.1.8"], capture_output=True, text=True,
            env={**os.environ, "PATH": self.path, "GH_LOG": str(self.log), "GH_BODY": str(self.body), "GH_FAIL": fail},
        )

    def test_the_release_becomes_a_pre_release_with_the_line_on_top_once(self):
        self.body.write_text("### Fixed\n- Old notes.\n")
        for _ in range(2):
            result = self.run_script()
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        notes = self.body.read_text().splitlines()
        self.assertTrue(notes[0].startswith("> **Withdrawn:**"))
        self.assertEqual(notes[1:], ["", "### Fixed", "- Old notes."])
        edits = [line for line in self.log.read_text().splitlines() if line.startswith("release edit")]
        self.assertEqual(len(edits), 2)
        self.assertTrue(all("v0.1.8 --prerelease --notes-file" in line for line in edits))

    def test_a_tag_with_no_release_is_reported_and_skipped(self):
        result = self.run_script(fail="release not found")
        self.assertEqual(result.returncode, 0)
        self.assertIn("::warning::v0.1.8 has no GitHub release", result.stdout)
        self.assertNotIn("release edit", self.log.read_text())

    def test_any_other_failure_stops_the_run(self):
        for command in ("mark", "refuse"):
            with self.subTest(command=command):
                result = self.run_script(fail="HTTP 502", command=command)
                self.assertEqual(result.returncode, 1)
                self.assertIn("Could not read the GitHub release", result.stdout)
                self.assertNotIn("release edit", self.log.read_text())

    def test_publishing_refuses_a_withdrawn_release_and_says_to_release_a_higher_version(self):
        self.body.write_text("### Fixed\n- Old notes.\n")
        self.assertEqual(self.run_script(command="mark").returncode, 0)
        result = self.run_script(command="refuse")
        self.assertEqual(result.returncode, 1)
        self.assertIn("::error::v0.1.8 was withdrawn", result.stdout)
        self.assertIn("Release a higher version instead.", result.stdout)
        self.assertEqual(self.log.read_text().count("release edit"), 1)

    def test_a_withdrawn_release_whose_notes_were_saved_with_crlf_is_still_withdrawn(self):
        # A browser saves the notes field with CRLF line ends.
        self.body.write_bytes(b"> **Withdrawn:** This version is no longer offered as an update. Use a later version.\r\n\r\nOld.\r\n")
        result = self.run_script(command="refuse")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(self.run_script(command="mark").returncode, 0)
        self.assertEqual(self.body.read_bytes().count(b"Withdrawn:"), 1)

    def test_publishing_goes_ahead_for_a_release_not_withdrawn_or_not_yet_made(self):
        for notes in ("### Fixed\n- Notes.\n", "", "Notes that quote it later:\n> **Withdrawn:** This version is no longer offered as an update. Use a later version.\n"):
            with self.subTest(notes=notes):
                self.body.write_text(notes)
                result = self.run_script(command="refuse")
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        result = self.run_script(fail="release not found", command="refuse")
        self.assertEqual(result.returncode, 0)
        self.assertNotIn("::warning::", result.stdout)
        self.assertNotIn("release edit", self.log.read_text())

    def test_an_unknown_command_or_no_tag_is_refused(self):
        for args in (["v0.1.8"], ["mark"], ["check", "v0.1.8"]):
            with self.subTest(args=args):
                result = subprocess.run(["bash", str(HERE / "withdraw-release.sh"), *args], capture_output=True, text=True)
                self.assertEqual(result.returncode, 2)
                self.assertIn("usage:", result.stderr)


class CheckSecretsTests(unittest.TestCase):
    def test_a_withdraw_needs_the_buckets_values_and_both_sparkle_keys(self):
        values = {
            "R2_ACCESS_KEY_ID": "abc", "R2_SECRET_ACCESS_KEY": "def", "R2_S3_ENDPOINT": "https://r2.example.com",
            "R2_BUCKET": "downloads", "DOWNLOADS_URL": "https://downloads.example.com/app/",
        }
        keys = {"SPARKLE_ED_PRIVATE_KEY": "B" * 43 + "=", "SPARKLE_ED_PUBLIC_KEY": "A" * 43 + "="}
        environment = {key: value for key, value in os.environ.items() if key not in values and key not in keys}
        script = ["bash", str(HERE / "check-secrets.sh"), "withdraw"]
        for missing in keys:
            with self.subTest(missing=missing):
                given = {key: value for key, value in keys.items() if key != missing}
                result = subprocess.run(script, capture_output=True, text=True, env={**environment, **values, **given})
                self.assertEqual(result.returncode, 1)
                self.assertIn(f"{missing} is not set.", result.stdout)
        ok = subprocess.run(script, capture_output=True, text=True, env={**environment, **values, **keys})
        self.assertEqual(ok.returncode, 0, ok.stdout)
        self.assertNotIn("B" * 43, ok.stdout + ok.stderr)


class ReleaseWorkflowTests(unittest.TestCase):
    """What release.yml must keep, read as text: no YAML parser is needed for these."""

    def setUp(self):
        self.text = (HERE.parent.parent / ".github/workflows/release.yml").read_text()

    def test_the_repository_token_is_given_only_to_the_steps_that_read_or_write_the_release(self):
        publish = self.text[self.text.index("\n  publish:"):self.text.index("\n  dry-run-appcast:")]
        job_env = publish[publish.index("\n    env:"):publish.index("\n    steps:")]
        self.assertNotIn("GH_TOKEN", job_env)
        self.assertEqual(publish.count("GH_TOKEN"), 2)
        refuse = publish[publish.index("- name: Refuse a withdrawn tag"):publish.index("- name: Check the environment's values")]
        step = publish[publish.index("- name: Create the GitHub release"):publish.index("- name: Upload to the downloads bucket")]
        self.assertIn("GH_TOKEN: ${{ github.token }}", refuse)
        self.assertIn("GH_TOKEN: ${{ github.token }}", step)

    def test_the_stable_download_is_replaced_only_by_the_newest_release(self):
        upload = self.text[self.text.index("- name: Upload to the downloads bucket"):self.text.index("\n  dry-run-appcast:")]
        guard = upload.index("newest.py")
        self.assertLess(guard, upload.index('"$APP_DOWNLOAD_NAME.dmg"'))
        self.assertLess(upload.index('"$APP_DOWNLOAD_NAME.dmg"'), upload.index("appcast.xml application/xml"))

    def test_the_appcast_upload_is_the_last_upload_to_the_bucket(self):
        publish = self.text[self.text.index("\n  publish:"):self.text.index("\n  dry-run-appcast:")]
        calls = [line for line in publish.splitlines() if "upload-r2.sh" in line and not line.lstrip().startswith("#")]
        self.assertGreaterEqual(len(calls), 3)
        self.assertIn("appcast.xml application/xml", calls[-1])
        self.assertEqual(sum("appcast.xml" in call for call in calls), 1)

    def test_the_release_is_titled_with_the_app_name_and_version_on_create_and_on_rebuild(self):
        step = self.text[self.text.index("- name: Create the GitHub release"):self.text.index("- name: Upload to the downloads bucket")]
        self.assertIn('title="$APP_DISPLAY_NAME ${TAG#v}"', step)
        self.assertEqual(step.count('--title "$title"'), 2)

    def test_the_disk_image_is_named_without_spaces_which_github_would_turn_into_dots(self):
        self.assertIn('echo "file=${APP_DOWNLOAD_NAME}-${tag#v}.dmg"', self.text)
        info = subprocess.run(
            ["bash", str(HERE / "app-info.sh")], check=True, capture_output=True, text=True,
        ).stdout.splitlines()
        values = dict(line.split("=", 1) for line in info)
        self.assertEqual(values["APP_DOWNLOAD_NAME"], values["APP_DISPLAY_NAME"].replace(" ", "-"))
        self.assertNotIn(" ", values["APP_DOWNLOAD_NAME"])

    def test_the_app_inside_the_disk_image_is_assessed_after_the_image_is_stapled_and_before_the_sparkle_signature(self):
        stapled = self.text.index("- name: Sign, notarize and staple the disk image")
        mounted = self.text.index("- name: Assess the app inside the disk image")
        signed = self.text.index("- name: Sign the disk image for Sparkle")
        self.assertLess(stapled, mounted)
        self.assertLess(mounted, signed)
        step = self.text[mounted:signed]
        self.assertNotIn("\n        if:", step)
        self.assertIn("verify-image.sh", step)
        self.assertIn("MODE: ${{ github.event_name == 'push' && 'signed' || 'adhoc' }}", step)

    def test_a_pull_request_never_starts_it_and_a_dry_run_is_on_demand(self):
        triggers = self.text[self.text.index("\non:"):self.text.index("\nconcurrency:")]
        self.assertNotIn("pull_request", triggers)
        self.assertIn("workflow_dispatch:", triggers)
        self.assertIn("tags: ['v*']", triggers)

    def test_the_verify_step_and_the_profile_step_get_what_they_compare(self):
        verify = self.text[self.text.index("- name: Verify the app"):self.text.index("- name: Notarize and staple the app")]
        self.assertIn("SPARKLE_ED_PUBLIC_KEY: ${{ github.event_name == 'push' && secrets.SPARKLE_ED_PUBLIC_KEY || '' }}", verify)
        fetch = self.text[self.text.index("- name: Fetch the provisioning profile"):self.text.index("- name: Archive\n")]
        self.assertIn("APPLE_TEAM_ID: ${{ secrets.APPLE_TEAM_ID }}", fetch)

    def test_the_disk_image_is_published_at_the_address_its_bytes_make_and_the_appcast_points_there(self):
        publish = self.text[self.text.index("\n  publish:"):self.text.index("\n  dry-run-appcast:")]
        self.assertIn('echo "ADDRESS=$address" >> "$GITHUB_ENV"', publish)
        upload = publish[publish.index("- name: Upload to the downloads bucket"):]
        self.assertIn('upload-r2.sh "$dmg" "$ADDRESS" application/x-apple-diskimage "public, max-age=31536000, immutable"', upload)
        self.assertIn('verify-public.sh "${DOWNLOADS_URL}${ADDRESS}" "$dmg"', upload)
        self.assertNotIn('"$FILE"', upload)
        appcast_step = publish[publish.index("- name: Build the appcast"):publish.index("- name: Upload to the downloads bucket")]
        self.assertIn('--file-name "$ADDRESS"', appcast_step)
        self.assertNotIn('--file-name "$FILE"', appcast_step)
        self.assertLess(
            publish.index("- name: Name the address of the disk image"), publish.index("- name: Create the GitHub release")
        )

    def test_the_appcast_is_signed_in_publish_after_it_is_built_and_before_it_is_uploaded(self):
        publish = self.text[self.text.index("\n  publish:"):self.text.index("\n  dry-run-appcast:")]
        job_env = publish[publish.index("\n    env:"):publish.index("\n    steps:")]
        self.assertNotIn("SPARKLE_ED_PRIVATE_KEY", job_env)
        build = publish.index("- name: Build the appcast")
        sign = publish.index("- name: Sign the appcast")
        upload = publish.index("- name: Upload to the downloads bucket")
        self.assertLess(build, sign)
        self.assertLess(sign, upload)
        step = publish[sign:upload]
        self.assertIn("SPARKLE_ED_PRIVATE_KEY: ${{ secrets.SPARKLE_ED_PRIVATE_KEY }}", step)
        self.assertIn('feed_signature.py sign "$RUNNER_TEMP/appcast.xml"', step)
        self.assertIn('feed_signature.py verify "$RUNNER_TEMP/appcast.xml"', step)
        self.assertEqual(publish.count("SPARKLE_ED_PRIVATE_KEY: ${{"), 2)  # the secrets check and the signing step only
        self.assertNotIn("SPARKLE_ED_PRIVATE_KEY", publish[upload:])

    def test_the_served_appcast_is_checked_for_its_signature_and_is_the_last_upload(self):
        upload = self.text[self.text.index("- name: Upload to the downloads bucket"):self.text.index("\n  dry-run-appcast:")]
        self.assertIn("SPARKLE_ED_PUBLIC_KEY: ${{ secrets.SPARKLE_ED_PUBLIC_KEY }}", upload)
        self.assertEqual(upload.count("upload-r2.sh"), 3)
        last = upload.rindex("upload-r2.sh")
        self.assertIn("appcast.xml application/xml", upload[last:])
        self.assertIn('verify-public.sh "${DOWNLOADS_URL}appcast.xml" "$RUNNER_TEMP/appcast.xml" signed-feed', upload[last:])

    def test_a_dry_run_signs_its_feed_with_a_throwaway_key_and_checks_it(self):
        dry = workflow_jobs()["dry-run-appcast"]
        self.assertNotIn("secrets.", dry)
        generate = dry.index("feed_signature.py generate")
        sign = dry.index('feed_signature.py sign "$RUNNER_TEMP/artifacts/appcast.xml"')
        verify = dry.index('feed_signature.py verify "$RUNNER_TEMP/artifacts/appcast.xml"')
        self.assertLess(dry.index("appcast.py --feed"), generate)
        self.assertLess(generate, sign)
        self.assertLess(sign, verify)
        self.assertLess(verify, dry.index("upload-artifact"))
        self.assertIn("::add-mask::", dry)



COMMIT = "cf70b4ea05f6404dd8af9e012181e384f8d40991"
RUNNING = {"status": "in_progress", "conclusion": None}


def ci_run(run_id, status="completed", conclusion="success", attempt=1, event="push", branch="main", sha=COMMIT):
    return {"id": run_id, "status": status, "conclusion": conclusion, "run_attempt": attempt, "event": event,
            "head_branch": branch, "head_sha": sha, "html_url": f"https://github.com/example/example-app/actions/runs/{run_id}"}


def ci_job(job_id, name="Full CI", status="completed", conclusion="success"):
    return {"id": job_id, "name": name, "status": status, "conclusion": conclusion}


class FakeCi:
    """Answers each read of the commit's push runs with the next of `answers` (a list of runs, or an exception), the last
    one from then on, and each read of an attempt's jobs from `jobs`, keyed by run and attempt. Its clock moves only by
    the gate's own sleeps."""

    def __init__(self, *answers, jobs=None):
        self.answers = list(answers)
        self.jobs = jobs or {}
        self.reads = 0
        self.job_reads = []
        self.now = 0.0
        self.sleeps = []

    def get(self, path):
        # Far more reads than 100 minutes of polling makes, so a gate that never gives up fails instead of hanging.
        assert self.reads < 1000, "the gate never gave up"
        if path == full_ci.runs_path(COMMIT):
            answer = self.answers[min(self.reads, len(self.answers) - 1)]
            self.reads += 1
            if isinstance(answer, Exception):
                raise answer
            return {"total_count": len(answer), "workflow_runs": answer}
        match = re.fullmatch(r"actions/runs/(\d+)/attempts/(\d+)/jobs\?per_page=100", path)
        assert match, path
        key = (int(match.group(1)), int(match.group(2)))
        self.job_reads.append(key)
        answer = self.jobs[key]
        if isinstance(answer, Exception):
            raise answer
        return {"total_count": len(answer), "jobs": answer}

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds

    def wait(self, **options):
        return full_ci.wait(COMMIT, get=self.get, sleep=self.sleep, clock=lambda: self.now, log=lambda _: None, **options)


GREEN = {(5, 1): [ci_job(1, name="Build and test"), ci_job(2)]}


class FullCiGateTests(unittest.TestCase):
    def test_a_green_push_run_passes_at_once(self):
        ci = FakeCi([ci_run(5)], jobs=GREEN)
        verdict = ci.wait()
        self.assertEqual(verdict.state, "pass")
        self.assertIn("actions/runs/5 (attempt 1)", verdict.reason)
        self.assertEqual(ci.sleeps, [])
        self.assertEqual(ci.job_reads, [(5, 1)])

    def test_every_other_ending_of_full_ci_fails_at_once(self):
        for conclusion in ["failure", "cancelled", "timed_out", "skipped", "neutral", "action_required", "stale", None]:
            with self.subTest(conclusion=conclusion):
                ci = FakeCi([ci_run(5, conclusion="failure")], jobs={(5, 1): [ci_job(2, conclusion=conclusion)]})
                verdict = ci.wait()
                self.assertEqual(verdict.state, "fail")
                self.assertIn(f"ended {conclusion}", verdict.reason)
                self.assertEqual(ci.sleeps, [])

    def test_a_pull_request_run_or_another_branch_or_commit_never_counts(self):
        others = [ci_run(9, event="pull_request", branch="feature"), ci_run(10, branch="feature"),
                  ci_run(11, sha="0" * 40), ci_run(12, event="workflow_dispatch")]
        jobs = {(run, 1): [ci_job(run)] for run in [9, 10, 11, 12]}
        ci = FakeCi(others, jobs=jobs)
        verdict = ci.wait(interval=60, timeout=180)
        self.assertEqual(verdict.state, "fail")
        self.assertIn("has no ci.yml run from a push to main yet", verdict.reason)
        self.assertEqual(ci.job_reads, [])
        # A passing pull request run, even a newer one, never stands for main's own run.
        ci = FakeCi(others + [ci_run(5, **RUNNING)], others + [ci_run(5, conclusion="failure")],
                    jobs={**jobs, (5, 1): [ci_job(2, conclusion="failure")]})
        self.assertEqual(ci.wait().state, "fail")
        self.assertEqual(ci.job_reads, [(5, 1)])

    def test_a_push_run_in_progress_is_waited_for_and_its_full_ci_decides(self):
        ci = FakeCi([ci_run(5, **RUNNING)], [ci_run(5, **RUNNING)], [ci_run(5)], jobs=GREEN)
        self.assertEqual(ci.wait(interval=60).state, "pass")
        self.assertEqual(ci.sleeps, [60, 60])
        self.assertEqual(ci.job_reads, [(5, 1)])
        red = FakeCi([ci_run(5, status="queued", conclusion=None)], [ci_run(5, conclusion="failure")],
                     jobs={(5, 1): [ci_job(2, conclusion="failure")]})
        self.assertEqual(red.wait().state, "fail")

    def test_a_rerun_in_progress_after_a_failed_attempt_is_waited_for_then_decides(self):
        jobs = {(5, 1): [ci_job(2, conclusion="failure")], (5, 2): [ci_job(3)]}
        ci = FakeCi([ci_run(5, attempt=2, **RUNNING)], [ci_run(5, attempt=2, **RUNNING)], [ci_run(5, attempt=2)], jobs=jobs)
        verdict = ci.wait(interval=60)
        self.assertEqual(verdict.state, "pass")
        self.assertIn("(attempt 2)", verdict.reason)
        self.assertEqual(ci.sleeps, [60, 60])
        self.assertEqual(ci.job_reads, [(5, 2)])

    def test_a_completed_run_with_no_full_ci_job_fails_at_once(self):
        for jobs in [[], [ci_job(1, name="Classify changes", conclusion="cancelled"), ci_job(2, name="Draft CI")]]:
            with self.subTest(jobs=jobs):
                ci = FakeCi([ci_run(5, conclusion="cancelled")], jobs={(5, 1): jobs})
                verdict = ci.wait()
                self.assertEqual(verdict.state, "fail")
                self.assertIn("ended cancelled with no Full CI job", verdict.reason)
                self.assertEqual(ci.sleeps, [])

    def test_the_newest_push_run_decides(self):
        jobs = {(7, 1): [ci_job(70, conclusion="failure")], (8, 1): [ci_job(80, conclusion="cancelled")], (9, 1): [ci_job(90)]}
        self.assertEqual(FakeCi([ci_run(7), ci_run(9), ci_run(8)], jobs=jobs).wait().state, "pass")
        self.assertEqual(FakeCi([ci_run(9), ci_run(7)], jobs={**jobs, (9, 1): [ci_job(90, conclusion="failure")]}).wait().state, "fail")
        newer_running = FakeCi([ci_run(9), ci_run(10, **RUNNING)], [ci_run(9), ci_run(10, conclusion="failure")],
                               jobs={**jobs, (10, 1): [ci_job(100, conclusion="failure")]})
        self.assertEqual(newer_running.wait().state, "fail")
        self.assertEqual(newer_running.job_reads, [(10, 1)])

    def test_a_missing_push_run_is_waited_for_until_it_appears_and_passes(self):
        ci = FakeCi([], [], [ci_run(5, status="queued", conclusion=None)], [ci_run(5)], jobs=GREEN)
        self.assertEqual(ci.wait(interval=60).state, "pass")
        self.assertEqual(ci.sleeps, [60, 60, 60])

    def test_it_gives_up_when_the_time_runs_out(self):
        ci = FakeCi([ci_run(5, **RUNNING)])
        verdict = ci.wait(interval=60, timeout=100 * 60)
        self.assertEqual(verdict.state, "fail")
        self.assertIn("Gave up after 100 minutes", verdict.reason)
        self.assertIn("in_progress", verdict.reason)
        self.assertEqual(sum(ci.sleeps), 100 * 60)

    def test_it_gives_up_when_no_push_run_ever_appears(self):
        verdict = FakeCi([]).wait(interval=60, timeout=100 * 60)
        self.assertEqual(verdict.state, "fail")
        self.assertIn("Gave up after 100 minutes", verdict.reason)
        self.assertIn("has no ci.yml run from a push to main yet", verdict.reason)

    def test_the_production_limits_outlast_the_macos_job(self):
        self.assertEqual(full_ci.INTERVAL, 60)
        self.assertEqual(full_ci.TIMEOUT, 100 * 60)

    def test_api_errors_are_retried_and_then_fail_closed(self):
        error = full_ci.ApiError("HTTP 502")
        ci = FakeCi(error)
        verdict = ci.wait(retries=3, retry_delay=15)
        self.assertEqual(verdict.state, "fail")
        self.assertIn("after 4 tries", verdict.reason)
        self.assertEqual(ci.reads, 4)
        self.assertEqual(ci.sleeps, [15, 15, 15])
        jobs_fail = FakeCi([ci_run(5)], jobs={(5, 1): error})
        self.assertIn("after 4 tries", jobs_fail.wait(retries=3).reason)
        self.assertEqual(len(jobs_fail.job_reads), 4)

    def test_an_api_error_that_clears_does_not_count_against_later_ones(self):
        error = full_ci.ApiError("HTTP 502")
        running = [ci_run(5, **RUNNING)]
        ci = FakeCi(error, error, error, running, error, error, error, [ci_run(5)], jobs=GREEN)
        self.assertEqual(ci.wait(retries=3).state, "pass")

    def test_a_reply_that_is_not_runs_or_jobs_is_an_api_error(self):
        for reply in [{"message": "Not Found"}, {"workflow_runs": None}, {"workflow_runs": ["x"]}, []]:
            with self.subTest(reply=reply):
                with self.assertRaises(full_ci.ApiError):
                    full_ci.judge(COMMIT, lambda _: reply)
        replies = {full_ci.runs_path(COMMIT): {"workflow_runs": [ci_run(5)]}}
        with self.assertRaises(full_ci.ApiError):
            full_ci.judge(COMMIT, lambda path: replies.get(path, {"message": "Not Found"}))
        bin_dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, bin_dir)
        gh = bin_dir / "gh"
        for body, status in [("not json", 0), ("", 1)]:
            with self.subTest(body=body, status=status):
                gh.write_text(f"#!/bin/sh\nprintf '%s' '{body}'\necho 'gh: failed' >&2\nexit {status}\n")
                gh.chmod(0o755)
                with unittest.mock.patch.dict(os.environ, {"PATH": f"{bin_dir}:{os.environ['PATH']}"}):
                    with self.assertRaises(full_ci.ApiError):
                        full_ci.get_with_gh(full_ci.runs_path(COMMIT))

    def run_command(self, runs, jobs):
        """Runs the script as the workflow does, with a fake `gh` that answers runs and jobs and records what it was asked."""
        bin_dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, bin_dir)
        (bin_dir / "runs.json").write_text(json.dumps({"workflow_runs": runs}))
        (bin_dir / "jobs.json").write_text(json.dumps({"jobs": jobs}))
        gh = bin_dir / "gh"
        gh.write_text(
            f'#!/bin/sh\necho "$@" >> "{bin_dir}/args"\n'
            f'case "$2" in *"/jobs?"*) cat "{bin_dir}/jobs.json" ;; *) cat "{bin_dir}/runs.json" ;; esac\n'
        )
        gh.chmod(0o755)
        env = {**os.environ, "PATH": f"{bin_dir}:{os.environ['PATH']}", "GITHUB_REPOSITORY": "example/example-app"}
        result = subprocess.run(
            [sys.executable, str(HERE / "full_ci.py"), COMMIT], capture_output=True, text=True, env=env,
        )
        return result, (bin_dir / "args").read_text().splitlines()

    def test_the_command_reads_mains_push_runs_and_the_attempts_jobs_and_passes_on_success(self):
        result, args = self.run_command([ci_run(5, attempt=2)], [ci_job(2)])
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(args, [
            f"api repos/example/example-app/actions/workflows/ci.yml/runs?head_sha={COMMIT}&event=push&branch=main&per_page=100",
            "api repos/example/example-app/actions/runs/5/attempts/2/jobs?per_page=100",
        ])
        self.assertIn("succeeded", result.stdout)

    def test_the_command_fails_with_an_error_line_on_failure(self):
        result, _ = self.run_command([ci_run(5, conclusion="failure")], [ci_job(2, conclusion="failure")])
        self.assertEqual(result.returncode, 1)
        self.assertIn("::error::Full CI for", result.stdout)
        self.assertIn("ended failure", result.stdout)
        self.assertIn("rerun this workflow's failed jobs", result.stdout)

    def test_the_command_refuses_anything_but_a_full_sha(self):
        for commit in ["cf70b4e", COMMIT.upper(), COMMIT + "0", "v0.1.5", "", f"{COMMIT[:39]}g"]:
            with self.subTest(commit=commit):
                output = io.StringIO()
                with redirect_stdout(output):
                    status = full_ci.main(["full_ci.py", commit], get=lambda _: self.fail("read the CI"))
                self.assertEqual(status, 1)
                self.assertIn("is not a full commit SHA", output.getvalue())


RELEASE_WORKFLOW = HERE.parent.parent / ".github/workflows/release.yml"


def workflow_jobs():
    """release.yml's jobs by name, each as its text."""
    text = RELEASE_WORKFLOW.read_text()
    body = text[text.index("\njobs:\n") + len("\njobs:\n"):]
    starts = [(m.start(), m.group(1)) for m in re.finditer(r"^  ([a-z][a-z0-9-]*):$", body, re.MULTILINE)]
    return {
        name: body[start:(starts[i + 1][0] if i + 1 < len(starts) else len(body))]
        for i, (start, name) in enumerate(starts)
    }


def job_needs(jobs, job):
    match = re.search(r"^    needs: (\[[^\]]*\]|\S+)$", jobs[job], re.MULTILINE)
    if not match:
        return set()
    return {name.strip() for name in match.group(1).strip("[]").split(",") if name.strip()}


def job_header(jobs, job):
    return jobs[job][:jobs[job].index("\n    steps:")]


class ReleaseGateWorkflowTests(unittest.TestCase):
    """The gate runs before every job that can read a secret, and reads none itself."""

    def setUp(self):
        self.jobs = workflow_jobs()

    def needs(self, job):
        return job_needs(self.jobs, job)

    def test_build_needs_the_gate(self):
        self.assertIn("gate", self.needs("build"))

    def test_every_other_job_waits_for_the_gate(self):
        for job in self.jobs:
            # A withdraw publishes no new build, so it has no commit to gate.
            if job in ("gate", "withdraw-ref", "withdraw"):
                continue
            with self.subTest(job=job):
                seen, todo = set(), [job]
                while todo:
                    for need in self.needs(todo.pop()) - seen:
                        seen.add(need)
                        todo.append(need)
                self.assertIn("gate", seen)

    def test_no_job_runs_after_a_job_it_needs_did_not_succeed(self):
        # A status function in a job's `if:` replaces the implied `success()`, so the job would run after a failed gate.
        for job, text in self.jobs.items():
            with self.subTest(job=job):
                header = text[:text.index("\n    steps:")]
                self.assertNotRegex(header, r"\b(always|cancelled|failure)\(\)")

    def test_the_gate_holds_no_environment_reads_no_secret_and_only_reads_actions(self):
        gate = self.jobs["gate"]
        self.assertNotIn("environment:", gate)
        self.assertNotIn("secrets.", gate)
        self.assertEqual(self.needs("gate"), set())
        permissions = gate[gate.index("\n    permissions:\n"):gate.index("\n    steps:")]
        self.assertEqual(
            sorted(line.strip() for line in permissions.splitlines()[2:]), ["actions: read", "contents: read"],
        )
        self.assertIn('python3 Scripts/release/full_ci.py "$commit"', gate)

    def test_the_gate_outlasts_the_scripts_wait(self):
        minutes = int(re.search(r"^    timeout-minutes: (\d+)$", self.jobs["gate"], re.MULTILINE).group(1))
        self.assertGreater(minutes * 60, full_ci.TIMEOUT)

    def test_a_tag_checks_its_own_commit_and_only_a_dry_run_may_name_another(self):
        gate = self.jobs["gate"]
        self.assertIn('commit="$GITHUB_SHA"', gate)
        self.assertIn('if [ "$EVENT" != push ] && [ -n "$GATE_COMMIT" ]; then commit="$GATE_COMMIT"; fi', gate)

    def test_a_commit_off_main_is_refused_before_the_wait(self):
        gate = self.jobs["gate"]
        self.assertIn("fetch-depth: 0", gate)
        self.assertLess(gate.index('git merge-base --is-ancestor "$commit" origin/main'), gate.index("full_ci.py"))



class WithdrawWorkflowTests(unittest.TestCase):
    """What a withdraw run of release.yml runs, and in what order."""

    def setUp(self):
        self.text = RELEASE_WORKFLOW.read_text()

    def jobs(self):
        return workflow_jobs()

    def header(self, job):
        return job_header(workflow_jobs(), job)

    def test_a_withdraw_run_builds_and_publishes_nothing(self):
        triggers = self.text[self.text.index("\non:"):self.text.index("\nconcurrency:")]
        self.assertIn("      withdraw:\n", triggers)
        jobs = self.jobs()

        def skipped(job):
            # A job whose own `if` leaves out a withdraw run is skipped, and so is every job that needs it, since no job's
            # `if` holds a status function (ReleaseGateWorkflowTests).
            condition = re.search(r"^    if: (.*)$", self.header(job), re.MULTILINE)
            if condition and ("!inputs.withdraw" in condition.group(1) or condition.group(1) == "github.event_name == 'push'"):
                return True
            return any(skipped(need) for need in job_needs(jobs, job))

        for job in jobs:
            if job in ("withdraw-ref", "withdraw"):
                continue
            with self.subTest(job=job):
                self.assertTrue(skipped(job), f"{job} runs in a withdraw run")
        self.assertIn("if: ${{ !inputs.withdraw }}", self.header("gate"))
        self.assertIn("needs: build", self.header("publish"))

    def test_only_the_withdraw_job_holds_the_environment_after_a_check_that_holds_none(self):
        check = self.jobs()["withdraw-ref"]
        self.assertIn("if: github.event_name == 'workflow_dispatch' && inputs.withdraw != ''", check)
        self.assertNotIn("environment:", check)
        self.assertNotIn("secrets.", check)
        self.assertEqual(re.findall(r"^      ([a-z-]+): ([a-z]+)$", check, re.MULTILINE), [("contents", "read")])
        withdraw = self.header("withdraw")
        self.assertIn("needs: withdraw-ref", withdraw)
        self.assertIn("environment: release", withdraw)
        self.assertIn("group: release-publish", withdraw)
        self.assertIn("group: release-publish", self.header("publish"))

    def test_the_check_refuses_a_ref_that_is_not_a_release_tag_and_a_tag_that_is_not_a_version(self):
        check = self.jobs()["withdraw-ref"]
        script = check[check.index("run: |") + len("run: |"):]
        script = "\n".join(line[10:] for line in script[:script.index("\n      - ")].splitlines())
        for withdraw, ref_type, ref_name, ok in (
            ("v0.1.8", "tag", "v0.1.9", True),
            ("v0.1.8", "branch", "main", False),
            ("v0.1.8", "branch", "v0.1.9", False),
            ("v0.1.8", "tag", "nightly", False),
            ("0.1.8", "tag", "v0.1.9", False),
            ("v0.1.8; echo", "tag", "v0.1.9", False),
        ):
            with self.subTest(withdraw=withdraw, ref_type=ref_type, ref_name=ref_name):
                result = subprocess.run(
                    ["bash", "-e", "-c", script], capture_output=True, text=True,
                    env={**os.environ, "WITHDRAW": withdraw, "REF_TYPE": ref_type, "REF_NAME": ref_name},
                )
                self.assertEqual(result.returncode == 0, ok, result.stdout)
                if ref_type != "tag" and withdraw.startswith("v0"):
                    self.assertIn("gh workflow run release.yml --ref <newest tag> -f withdraw=v0.1.8", result.stdout)

    def test_the_check_refuses_a_tag_whose_commit_is_not_on_main(self):
        check = self.jobs()["withdraw-ref"]
        step = check[check.index("- name: Refuse a tag whose commit is not on main"):]
        script = step[step.index("run: |") + len("run: |"):]
        script = "\n".join(line[10:] for line in script.splitlines())
        self.assertLess(check.index("fetch-depth: 0"), check.index("- name: Refuse a tag whose commit is not on main"))
        repo = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, repo)

        def git(*args):
            return subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True, text=True).stdout.strip()

        git("init", "-q")
        git("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "--allow-empty", "-m", "on main")
        on_main = git("rev-parse", "HEAD")
        git("update-ref", "refs/remotes/origin/main", on_main)
        git("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "--allow-empty", "-m", "off main")
        off_main = git("rev-parse", "HEAD")
        for sha, ok in ((on_main, True), (off_main, False)):
            with self.subTest(on_main=ok):
                result = subprocess.run(
                    ["bash", "-e", "-c", script], capture_output=True, text=True, cwd=repo,
                    env={**os.environ, "GITHUB_SHA": sha, "REF_NAME": "v0.1.9"},
                )
                self.assertEqual(result.returncode == 0, ok, result.stdout + result.stderr)
                if not ok:
                    self.assertIn("not on main's history", result.stdout)

    def test_the_withdraw_job_changes_the_feed_last_and_reads_it_back(self):
        withdraw = self.jobs()["withdraw"]
        calls = [line.strip() for line in withdraw.splitlines() if "upload-r2.sh" in line or "verify-public.sh" in line]
        self.assertEqual(len(calls), 4)
        self.assertIn('"$APP_DOWNLOAD_NAME.dmg"', calls[0])
        self.assertIn('appcast.xml application/xml', calls[2])
        self.assertIn('verify-public.sh "${DOWNLOADS_URL}appcast.xml" "$RUNNER_TEMP/appcast.xml" signed-feed', calls[3])
        steps = re.findall(r"^      - name: (.*)$", withdraw, re.MULTILINE)
        self.assertEqual(steps[-1], "Upload to the downloads bucket")
        order = [withdraw.index(text) for text in (
            "check-secrets.sh withdraw", "--withdraw \"$WITHDRAW\"", "fetch-download.sh",
            'feed_signature.py sign "$RUNNER_TEMP/appcast.xml"', 'feed_signature.py verify "$RUNNER_TEMP/appcast.xml"',
            'withdraw-release.sh mark "$WITHDRAW"', "upload-r2.sh",
        )]
        self.assertEqual(order, sorted(order))
        self.assertEqual(withdraw.count("GH_TOKEN"), 1)
        mark = withdraw[withdraw.index("- name: Mark the GitHub release withdrawn"):withdraw.index("- name: Upload to the downloads bucket")]
        self.assertIn("GH_TOKEN: ${{ github.token }}", mark)

    def test_the_withdraw_job_holds_the_private_key_only_to_check_it_and_sign_the_appcast(self):
        withdraw = self.jobs()["withdraw"]
        self.assertNotIn("SPARKLE_ED_PRIVATE_KEY", self.header("withdraw"))
        self.assertEqual(withdraw.count("SPARKLE_ED_PRIVATE_KEY: ${{"), 2)
        check = withdraw[withdraw.index("- name: Check the environment's values"):withdraw.index("- name: Take the tag out")]
        sign = withdraw[withdraw.index("- name: Sign the appcast"):withdraw.index("- name: Mark the GitHub release withdrawn")]
        self.assertIn("SPARKLE_ED_PRIVATE_KEY: ${{ secrets.SPARKLE_ED_PRIVATE_KEY }}", check)
        self.assertIn("SPARKLE_ED_PRIVATE_KEY: ${{ secrets.SPARKLE_ED_PRIVATE_KEY }}", sign)
        self.assertEqual(
            sorted(re.findall(r"^          ([A-Z_]+):", sign, re.MULTILINE)), ["SPARKLE_ED_PRIVATE_KEY", "SPARKLE_ED_PUBLIC_KEY"],
        )

    def test_publish_refuses_a_withdrawn_tag_before_it_writes_anything(self):
        publish = self.jobs()["publish"]
        refuse = publish.index("- name: Refuse a withdrawn tag")
        step = publish[refuse:publish.index("- name:", refuse + 1)]
        self.assertIn('withdraw-release.sh refuse "$TAG"', step)
        self.assertIn("GH_TOKEN: ${{ github.token }}", step)
        for write in ("- name: Create the GitHub release", "upload-r2.sh"):
            self.assertLess(refuse, publish.index(write))


class SignedFeedWorkflowTests(unittest.TestCase):
    """Every job that uploads the appcast signs it first and checks the served bytes' signature, so a client that
    requires a signed feed never reads one without."""

    def test_every_job_that_uploads_the_appcast_signs_and_verifies_it_first(self):
        uploading = {}
        for job, text in workflow_jobs().items():
            for match in re.finditer(r'upload-r2\.sh "([^"]+)" appcast\.xml ', text):
                uploading.setdefault(job, []).append((match.start(), match.group(1)))
        self.assertEqual(sorted(uploading), ["publish", "withdraw"])
        for job, uploads in uploading.items():
            text = workflow_jobs()[job]
            for at, path in uploads:
                with self.subTest(job=job, path=path):
                    sign = text.find(f'feed_signature.py sign "{path}"')
                    verify = text.find(f'feed_signature.py verify "{path}"')
                    self.assertNotEqual(sign, -1, f"{job} uploads {path} unsigned")
                    self.assertLess(sign, verify)
                    self.assertLess(verify, at)
                    self.assertEqual(text.count(f'feed_signature.py sign "{path}"'), 1)
                    # Nothing writes the appcast between signing and the upload.
                    between = text[verify:at]
                    self.assertNotIn("appcast.py", between)
                    self.assertNotRegex(between, r'>\s*"?' + re.escape(path))
                    served = text[at:]
                    self.assertIn(f'verify-public.sh "${{DOWNLOADS_URL}}appcast.xml" "{path}" signed-feed', served)

    def test_a_feed_that_does_not_verify_stops_the_job_before_anything_is_published(self):
        # The app requires a signed feed, so one unsigned appcast would stop every installed copy updating.
        for job in ("publish", "withdraw"):
            text = workflow_jobs()[job]
            with self.subTest(job=job):
                verify = text.index('feed_signature.py verify "$RUNNER_TEMP/appcast.xml"')
                publishing = [
                    m.start() for m in re.finditer(r"\bgh release (create|upload|edit)\b|upload-r2\.sh|withdraw-release\.sh mark", text)
                ]
                self.assertTrue(publishing)
                self.assertLess(verify, min(publishing))
                # An `if:` or `continue-on-error` on the checking step or a later one would let the job go on past it.
                step = text.rindex("- name:", 0, verify)
                self.assertNotRegex(text[step:], r"(?m)^        (if|continue-on-error):")
                self.assertNotIn("|| true", text[step:text.index("\n\n", verify)])

    def test_every_job_that_signs_the_appcast_checks_it_needs_both_keys(self):
        check = (HERE / "check-secrets.sh").read_text()
        cases = {
            name.strip(): body
            for names, body in re.findall(r"^  ([a-z |]+)\)\n(.*?)^    ;;", check, re.MULTILINE | re.DOTALL)
            for name in names.split("|")
        }
        for job in ("publish", "withdraw"):
            with self.subTest(job=job):
                self.assertIn("require SPARKLE_ED_PRIVATE_KEY", cases[job])
                self.assertIn("require SPARKLE_ED_PUBLIC_KEY", cases[job])



if __name__ == "__main__":
    sys.exit(unittest.main())
