"""Unit tests for the catalog refresh and freshness pipeline."""

from __future__ import annotations

import importlib.util
import json
import sys
import tempfile
import unittest
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

_SCRIPT = Path(__file__).resolve().parents[1] / "refresh-catalog.py"
_spec = importlib.util.spec_from_file_location("refresh_catalog", _SCRIPT)
assert _spec and _spec.loader
refresh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(refresh)


ENTRY = """id = "slack"
name = "Slack"
bundle_id = "com.tinyspeck.slackmacgap"
install_path = "/Applications/Slack.app"
installer_type = "pkg"
expected_team_id = "BQR82RBBHL"

[download_url]
arm64 = "https://example.test/Slack-arm64.dmg"
x86_64 = "https://example.test/Slack-x64.dmg"

[version_source]
type = "vendor_json"
url = "https://example.test/version.json"
json_pointer = "/version"
"""


HASH_A = "a" * 64
HASH_B = "b" * 64
HASH_C = "c" * 64


class SetValueTests(unittest.TestCase):
    def test_updates_an_existing_top_level_key(self) -> None:
        text = refresh.set_top_level(ENTRY, "last_verified_at", "2026-12-13")
        self.assertIn('last_verified_at = "2026-12-13"', text)
        self.assertLess(text.index("last_verified_at"), text.index("[download_url]"))

    def test_inserts_a_missing_top_level_key_before_the_first_table(self) -> None:
        text = refresh.set_top_level(ENTRY, "published_at", "2026-12-01")
        self.assertIn('published_at = "2026-12-01"', text)
        self.assertLess(text.index("published_at"), text.index("[download_url]"))

    def test_updates_an_existing_value(self) -> None:
        text = refresh.set_top_level(
            ENTRY.replace("name = \"Slack\"", 'name = "Slack"\nlast_verified_at = "2026-01-01"'),
            "last_verified_at",
            "2026-12-13",
        )
        self.assertIn('last_verified_at = "2026-12-13"', text)
        self.assertNotIn("2026-01-01", text)


class HashTests(unittest.TestCase):
    def test_reads_the_base_and_variation_hashes(self) -> None:
        cask = {
            "url": "https://example.test/App-arm64.dmg",
            "sha256": HASH_A,
            "variations": {
                "sonoma": {"url": "https://example.test/App-x64.dmg", "sha256": HASH_B}
            },
        }
        self.assertEqual(
            refresh.cask_hash_for(cask, "https://example.test/App-arm64.dmg"), HASH_A
        )
        self.assertEqual(
            refresh.cask_hash_for(cask, "https://example.test/App-x64.dmg"), HASH_B
        )

    def test_skips_no_check_and_invalid_hashes(self) -> None:
        cask = {"url": "https://example.test/App.dmg", "sha256": "no_check"}
        self.assertIsNone(refresh.cask_hash_for(cask, "https://example.test/App.dmg"))
        cask["sha256"] = "not-a-hash"
        self.assertIsNone(refresh.cask_hash_for(cask, "https://example.test/App.dmg"))

    def test_accepts_a_dict_of_hashes(self) -> None:
        cask = {"url": "https://example.test/App.dmg", "sha256": {"arm64": HASH_C}}
        self.assertEqual(refresh.cask_hash_for(cask, "https://example.test/App.dmg"), HASH_C)

    def test_writes_per_architecture_hashes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "slack.toml"
            path.write_text(ENTRY)
            cask = {
                "url": "https://example.test/Slack-arm64.dmg",
                "sha256": HASH_A,
                "variations": {
                    "sonoma": {
                        "url": "https://example.test/Slack-x64.dmg",
                        "sha256": HASH_B,
                    }
                },
            }
            changed = refresh.update_hashes(path, cask)
            self.assertEqual(changed, 2)
            text = path.read_text()
            self.assertIn(f'sha256_arm64 = "{HASH_A}"', text)
            self.assertIn(f'sha256_x86_64 = "{HASH_B}"', text)
            self.assertNotIn("sha256 =", text)


class FreshnessTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.catalog = Path(self.tmp.name)
        (self.catalog / "slack.toml").write_text(ENTRY)
        self.original = refresh.CATALOG
        refresh.CATALOG = self.catalog

    def tearDown(self) -> None:
        refresh.CATALOG = self.original
        self.tmp.cleanup()

    def test_stamps_missing_last_verified_at(self) -> None:
        stamped = refresh.stamp_entries(
            {"slack": {"status": "update"}},
            set(),
            date(2026, 12, 13),
            set(),
        )
        self.assertEqual(stamped, {"slack"})
        self.assertIn(
            'last_verified_at = "2026-12-13"', (self.catalog / "slack.toml").read_text()
        )

    def test_refreshes_a_stale_stamp(self) -> None:
        path = self.catalog / "slack.toml"
        path.write_text(refresh.set_top_level(ENTRY, "last_verified_at", "2026-11-01"))
        stamped = refresh.stamp_entries(
            {"slack": {"status": "up to date"}},
            set(),
            date(2026, 12, 13),
            set(),
        )
        self.assertEqual(stamped, {"slack"})

    def test_leaves_a_fresh_unchanged_stamp_alone(self) -> None:
        path = self.catalog / "slack.toml"
        path.write_text(refresh.set_top_level(ENTRY, "last_verified_at", "2026-12-10"))
        stamped = refresh.stamp_entries(
            {"slack": {"status": "up to date"}},
            set(),
            date(2026, 12, 13),
            set(),
        )
        self.assertEqual(stamped, set())

    def test_stamps_a_content_change_even_when_fresh(self) -> None:
        path = self.catalog / "slack.toml"
        path.write_text(refresh.set_top_level(ENTRY, "last_verified_at", "2026-12-10"))
        stamped = refresh.stamp_entries(
            {"slack": {"status": "update"}},
            {"slack"},
            date(2026, 12, 13),
            set(),
        )
        self.assertEqual(stamped, {"slack"})

    def test_does_not_stamp_a_failed_check(self) -> None:
        stamped = refresh.stamp_entries(
            {"slack": {"status": "error"}},
            {"slack"},
            date(2026, 12, 13),
            set(),
        )
        self.assertEqual(stamped, set())
        self.assertNotIn(
            "last_verified_at", (self.catalog / "slack.toml").read_text()
        )

    def test_stale_entries_include_missing_stamps(self) -> None:
        self.assertEqual(refresh.stale_entries(date(2026, 12, 13)), {"slack"})

    def test_stale_entries_ignore_a_recent_stamp(self) -> None:
        path = self.catalog / "slack.toml"
        path.write_text(refresh.set_top_level(ENTRY, "last_verified_at", "2026-12-10"))
        self.assertEqual(refresh.stale_entries(date(2026, 12, 13)), set())


class CheckReportTests(unittest.TestCase):
    def test_loads_rows_by_app_id(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "check.json"
            path.write_text(
                json.dumps(
                    {
                        "apps": [
                            {"app_id": "slack", "status": "update"},
                            {"app_id": "zoom", "status": "error", "error": "timeout"},
                        ]
                    }
                )
            )
            rows = refresh.load_check_report(path)
            self.assertEqual(rows["slack"]["status"], "update")
            self.assertEqual(rows["zoom"]["status"], "error")

    def test_age_days_handles_bad_dates(self) -> None:
        self.assertEqual(refresh.age_days("2026-12-01", date(2026, 12, 13)), 12)
        self.assertIsNone(refresh.age_days("not-a-date", date(2026, 12, 13)))
        self.assertIsNone(refresh.age_days(None, date(2026, 12, 13)))


class RuneRefreshTests(unittest.TestCase):
    def test_updates_both_architectures_from_the_release_manifest(self) -> None:
        from unittest import mock

        entry = """id = "rune"
name = "Rune"
bundle_id = "dev.rune"
install_path = "/Applications/Rune.app"
installer_type = "dmg"
expected_team_id = "YYZRWD888J"
sha256_arm64 = "1111111111111111111111111111111111111111111111111111111111111111"
sha256_x86_64 = "2222222222222222222222222222222222222222222222222222222222222222"

[download_url]
arm64 = "https://github.com/unstablebuild/rune/releases/download/v1.4.0/Rune-v1.4.0-darwin-arm64.dmg"
x86_64 = "https://github.com/unstablebuild/rune/releases/download/v1.4.0/Rune-v1.4.0-darwin-amd64.dmg"

[version_source]
type = "vendor_json"
url = "https://api.github.com/repos/unstablebuild/rune/releases/latest"
json_pointer = "/tag_name"
"""
        responses = {
            "https://api.github.com/repos/unstablebuild/rune/releases/latest": {
                "tag_name": "v1.5.0",
                "published_at": "2027-01-02T10:00:00Z",
            },
            "https://github.com/unstablebuild/rune/releases/download/v1.5.0/manifest-darwin-arm64.json": {
                "sha256": "a" * 64
            },
            "https://github.com/unstablebuild/rune/releases/download/v1.5.0/manifest-darwin-amd64.json": {
                "sha256": "b" * 64
            },
        }
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "rune.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            try:
                with mock.patch.object(
                    refresh, "fetch_json", side_effect=lambda url: responses[url]
                ), mock.patch.object(refresh, "exists", return_value=True):
                    changed = refresh.refresh_rune()
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 5)
        self.assertIn("Rune-v1.5.0-darwin-arm64.dmg", text)
        self.assertIn("Rune-v1.5.0-darwin-amd64.dmg", text)
        self.assertIn(f'sha256_arm64 = "{"a" * 64}"', text)
        self.assertIn(f'sha256_x86_64 = "{"b" * 64}"', text)
        self.assertIn('published_at = "2027-01-02"', text)


class GithubReleaseRefreshTests(unittest.TestCase):
    def test_updates_versioned_assets_and_digests(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"
sha256_arm64 = "1111111111111111111111111111111111111111111111111111111111111111"
sha256_x86_64 = "2222222222222222222222222222222222222222222222222222222222222222"

[download_url]
arm64 = "https://github.com/example/sample/releases/download/v1.0.0/Sample-1.0.0-arm64.dmg"
x86_64 = "https://github.com/example/sample/releases/download/v1.0.0/Sample-1.0.0-x64.dmg"

[version_source]
type = "vendor_json"
url = "https://api.github.com/repos/example/sample/releases/latest"
json_pointer = "/tag_name"
"""
        release = {
            "tag_name": "v2.0.0",
            "published_at": "2027-02-03T10:00:00Z",
            "assets": [
                {
                    "name": "Sample-2.0.0-arm64.dmg",
                    "browser_download_url": "https://github.com/example/sample/releases/download/v2.0.0/Sample-2.0.0-arm64.dmg",
                    "digest": "sha256:" + "a" * 64,
                },
                {
                    "name": "Sample-2.0.0-x64.dmg",
                    "browser_download_url": "https://github.com/example/sample/releases/download/v2.0.0/Sample-2.0.0-x64.dmg",
                    "digest": "sha256:" + "b" * 64,
                },
            ],
        }
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            try:
                with mock.patch.object(refresh, "fetch_json", return_value=release):
                    changed = refresh.refresh_github_releases()
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertGreaterEqual(changed, 5)
        self.assertIn("Sample-2.0.0-arm64.dmg", text)
        self.assertIn("Sample-2.0.0-x64.dmg", text)
        self.assertIn(f'sha256_arm64 = "{"a" * 64}"', text)
        self.assertIn(f'sha256_x86_64 = "{"b" * 64}"', text)
        self.assertIn('published_at = "2027-02-03"', text)

    def test_matches_underscore_tag_version_in_asset_name(self) -> None:
        assets = [
            {"name": "Archi-Mac-Silicon-5.13.0.dmg", "browser_download_url": "https://example/archi-arm.dmg", "digest": "sha256:" + "a" * 64},
            {"name": "Archi-Mac-5.13.0.dmg", "browser_download_url": "https://example/archi-x64.dmg", "digest": "sha256:" + "b" * 64},
        ]
        arm = refresh.pick_github_asset(
            assets,
            "arm64",
            "https://github.com/archimatetool/archi.io/releases/download/5_12_1/Archi-Mac-Silicon-5.12.1.dmg",
            "5_12_1",
            "5_13_0",
        )
        self.assertEqual(arm["name"], "Archi-Mac-Silicon-5.13.0.dmg")
        x64 = refresh.pick_github_asset(
            assets,
            "x86_64",
            "https://github.com/archimatetool/archi.io/releases/download/5_12_1/Archi-Mac-5.12.1.dmg",
            "5_12_1",
            "5_13_0",
        )
        self.assertEqual(x64["name"], "Archi-Mac-5.13.0.dmg")

    def test_matches_stable_asset_names_by_architecture(self) -> None:
        assets = [
            {"name": "Rune-darwin-arm64.dmg", "browser_download_url": "https://example/arm64.dmg", "digest": "sha256:" + "c" * 64},
            {"name": "Rune-darwin-amd64.dmg", "browser_download_url": "https://example/amd64.dmg", "digest": "sha256:" + "d" * 64},
        ]
        asset = refresh.pick_github_asset(
            assets,
            "x86_64",
            "https://github.com/example/rune/releases/download/v1.0.0/Rune-v1.0.0-darwin-amd64.dmg",
            "v1.0.0",
            "v2.0.0",
        )
        self.assertEqual(asset["name"], "Rune-darwin-amd64.dmg")


class SparkleRefreshTests(unittest.TestCase):
    def test_follows_the_latest_enclosure_and_digest(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "zip"
expected_team_id = "TEAM123456"
sha256_universal = "1111111111111111111111111111111111111111111111111111111111111111"

[download_url]
universal = "https://example.test/Sample-1.0.zip"

[version_source]
type = "sparkle_feed"
url = "https://example.test/appcast.xml"
use_enclosure_url = true
"""
        feed = """<?xml version="1.0"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <item>
      <sparkle:shortVersionString>1.0</sparkle:shortVersionString>
      <enclosure url="https://example.test/Sample-1.0.zip" />
    </item>
    <item>
      <sparkle:shortVersionString>2.1</sparkle:shortVersionString>
      <enclosure url="https://example.test/Sample-2.1.zip" />
    </item>
  </channel>
</rss>"""
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch", return_value=feed
                ), mock.patch.object(
                    refresh, "download_sha256", return_value="a" * 64
                ):
                    changed = refresh.refresh_sparkle_feeds(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 2)
        self.assertEqual(failed, set())
        self.assertIn("https://example.test/Sample-2.1.zip", text)
        self.assertIn(f'sha256_universal = "{"a" * 64}"', text)

    def test_rehashes_same_enclosure_when_feed_pub_date_changes(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"
published_at = "2026-01-01"
sha256_universal = "1111111111111111111111111111111111111111111111111111111111111111"

[download_url]
universal = "https://example.test/Sample-latest.dmg"

[version_source]
type = "sparkle_feed"
url = "https://example.test/appcast.xml"
use_enclosure_url = true
"""
        feed = """<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <item>
      <sparkle:shortVersionString>2.0</sparkle:shortVersionString>
      <pubDate>Mon, 02 Feb 2026 10:00:00 +0000</pubDate>
      <enclosure url="https://example.test/Sample-latest.dmg" />
    </item>
  </channel>
</rss>"""
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch", return_value=feed
                ), mock.patch.object(
                    refresh, "download_sha256", return_value="c" * 64
                ):
                    changed = refresh.refresh_sparkle_feeds(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 1)
        self.assertEqual(failed, set())
        self.assertIn(f'sha256_universal = "{"c" * 64}"', text)

    def test_skips_entries_without_enclosure_opt_in(self) -> None:
        from unittest import mock

        entry = """id = "fixed"
name = "Fixed"
bundle_id = "com.example.fixed"
install_path = "/Applications/Fixed.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"

[download_url]
universal = "https://example.test/Fixed.dmg"

[version_source]
type = "sparkle_feed"
url = "https://example.test/appcast.xml"
"""
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            (catalog / "fixed.toml").write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            try:
                with mock.patch.object(refresh, "fetch") as fetch:
                    changed = refresh.refresh_sparkle_feeds(set())
            finally:
                refresh.CATALOG = original
        self.assertEqual(changed, 0)
        fetch.assert_not_called()

    def test_prefers_build_version_when_requested(self) -> None:
        feed = """<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <item sparkle:version="100" sparkle:shortVersionString="9.9">
      <enclosure url="https://example.test/100.dmg" />
    </item>
    <item sparkle:version="200" sparkle:shortVersionString="1.0">
      <enclosure url="https://example.test/200.dmg" />
    </item>
  </channel>
</rss>"""
        version, url, _published = refresh.sparkle_latest(feed, True)
        self.assertEqual(version, "200")
        self.assertEqual(url, "https://example.test/200.dmg")
        version, url, _published = refresh.sparkle_latest(feed, False)
        self.assertEqual(version, "9.9")
        self.assertEqual(url, "https://example.test/100.dmg")


class VendorJsonRefreshTests(unittest.TestCase):
    def test_resolves_json_pointer_with_escapes_and_arrays(self) -> None:
        document = {"releases": [{"url": "https://example.test/a.dmg"}], "a/b": 1}
        self.assertEqual(
            refresh.json_pointer_get(document, "/releases/0/url"),
            "https://example.test/a.dmg",
        )
        self.assertEqual(refresh.json_pointer_get(document, "/a~1b"), 1)
        with self.assertRaises(KeyError):
            refresh.json_pointer_get(document, "/releases/2/url")

    def test_follows_download_url_pointer_and_updates_digest(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"
sha256_universal = "1111111111111111111111111111111111111111111111111111111111111111"

[download_url]
universal = "https://example.test/Sample-1.0.dmg"

[version_source]
type = "vendor_json"
url = "https://example.test/releases.json"
json_pointer = "/current/version"
download_url_pointer = "/current/url"
"""
        payload = {
            "current": {
                "version": "2.0",
                "url": "https://example.test/Sample-2.0.dmg",
            }
        }
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch_json", return_value=payload
                ) as fetch, mock.patch.object(
                    refresh, "download_sha256", return_value="a" * 64
                ):
                    changed = refresh.refresh_vendor_json_downloads(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 2)
        self.assertEqual(failed, set())
        self.assertEqual(fetch.call_count, 1)
        self.assertIn("https://example.test/Sample-2.0.dmg", text)
        self.assertIn(f'sha256_universal = "{"a" * 64}"', text)

    def test_builds_download_url_from_template(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"
sha256_universal = "1111111111111111111111111111111111111111111111111111111111111111"

[download_url]
universal = "https://example.test/App-1.0.dmg"

[version_source]
type = "vendor_json"
url = "https://example.test/releases.json"
json_pointer = "/current/version"
download_url_template = "https://example.test/App-{version}.dmg"
"""
        payload = {"current": {"version": "2.0"}}
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch_json", return_value=payload
                ), mock.patch.object(
                    refresh, "download_sha256", return_value="c" * 64
                ):
                    changed = refresh.refresh_vendor_json_downloads(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 2)
        self.assertEqual(failed, set())
        self.assertIn("https://example.test/App-2.0.dmg", text)
        self.assertIn(f'sha256_universal = "{"c" * 64}"', text)

    def test_updates_per_architecture_pointers_and_templates(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"
sha256_arm64 = "1111111111111111111111111111111111111111111111111111111111111111"
sha256_x86_64 = "2222222222222222222222222222222222222222222222222222222222222222"

[download_url]
arm64 = "https://example.test/1.0/app-1.0-arm.dmg"
x86_64 = "https://example.test/1.0/app-1.0-x64.dmg"

[version_source]
type = "vendor_json"
url = "https://example.test/releases.json"
json_pointer = "/version"
download_url_templates = { arm64 = "https://example.test/{version}/app-{version}-arm.dmg", x86_64 = "https://example.test/{version}/app-{version}-x64.dmg" }
"""
        payload = {"version": "2.0"}
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch_json", return_value=payload
                ), mock.patch.object(
                    refresh, "download_sha256",
                    side_effect=lambda url: "a" * 64 if "arm" in url else "b" * 64,
                ):
                    changed = refresh.refresh_vendor_json_downloads(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 4)
        self.assertEqual(failed, set())
        self.assertIn("https://example.test/2.0/app-2.0-arm.dmg", text)
        self.assertIn("https://example.test/2.0/app-2.0-x64.dmg", text)
        self.assertIn(f'sha256_arm64 = "{"a" * 64}"', text)
        self.assertIn(f'sha256_x86_64 = "{"b" * 64}"', text)

    def test_updates_per_architecture_pointer_urls(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"

[download_url]
arm64 = "https://example.test/1.0/arm.dmg"
x86_64 = "https://example.test/1.0/x64.dmg"

[version_source]
type = "vendor_json"
url = "https://example.test/releases.json"
json_pointer = "/version"
download_url_pointers = { arm64 = "/arm", x86_64 = "/x64" }
"""
        payload = {
            "version": "2.0",
            "arm": "https://example.test/2.0/arm.dmg",
            "x64": "https://example.test/2.0/x64.dmg",
        }
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch_json", return_value=payload
                ), mock.patch.object(
                    refresh, "download_sha256",
                    side_effect=lambda url: "c" * 64 if "arm" in url else "d" * 64,
                ):
                    changed = refresh.refresh_vendor_json_downloads(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 4)
        self.assertEqual(failed, set())
        self.assertIn("https://example.test/2.0/arm.dmg", text)
        self.assertIn("https://example.test/2.0/x64.dmg", text)

    def test_caches_shared_vendor_json_and_ignores_unchanged_url(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"

[download_url]
universal = "https://example.test/Sample-1.0.dmg"

[version_source]
type = "vendor_json"
url = "https://example.test/releases.json"
json_pointer = "/version"
download_url_pointer = "/url"
"""
        payload = {"version": "1.0", "url": "https://example.test/Sample-1.0.dmg"}
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            (catalog / "a.toml").write_text(entry)
            (catalog / "b.toml").write_text(entry.replace('id = "sample"', 'id = "sample-b"'))
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            try:
                with mock.patch.object(
                    refresh, "fetch_json", return_value=payload
                ) as fetch, mock.patch.object(refresh, "download_sha256") as hasher:
                    changed = refresh.refresh_vendor_json_downloads(set())
            finally:
                refresh.CATALOG = original
        self.assertEqual(changed, 0)
        self.assertEqual(fetch.call_count, 1)
        hasher.assert_not_called()


class RegexRefreshTests(unittest.TestCase):
    def test_builds_download_url_from_regex_template(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"
sha256_universal = "1111111111111111111111111111111111111111111111111111111111111111"

[download_url]
universal = "https://example.test/App-1.0.dmg"

[version_source]
type = "regex"
url = "https://example.test/changelog"
pattern = "Version: ([0-9.]+)"
group = 1
download_url_template = "https://example.test/App-{version}.dmg"
"""
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch", return_value="Version: 2.0"
                ), mock.patch.object(
                    refresh, "download_sha256", return_value="c" * 64
                ):
                    changed = refresh.refresh_regex_downloads(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 2)
        self.assertEqual(failed, set())
        self.assertIn("https://example.test/App-2.0.dmg", text)
        self.assertIn(f'sha256_universal = "{"c" * 64}"', text)

    def test_updates_per_architecture_templates_and_ignores_unchanged(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "dmg"
expected_team_id = "TEAM123456"
sha256_arm64 = "1111111111111111111111111111111111111111111111111111111111111111"
sha256_x86_64 = "2222222222222222222222222222222222222222222222222222222222222222"

[download_url]
arm64 = "https://example.test/2.0/app-arm.dmg"
x86_64 = "https://example.test/1.0/app-x64.dmg"

[version_source]
type = "regex"
url = "https://example.test/changelog"
pattern = "release ([0-9.]+)"
download_url_templates = { arm64 = "https://example.test/{version}/app-arm.dmg", x86_64 = "https://example.test/{version}/app-x64.dmg" }
"""
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(
                    refresh, "fetch", return_value="release 2.0"
                ) as fetch, mock.patch.object(
                    refresh, "download_sha256", return_value="d" * 64
                ) as hasher:
                    changed = refresh.refresh_regex_downloads(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 2)
        self.assertEqual(failed, set())
        self.assertEqual(fetch.call_count, 1)
        self.assertEqual(hasher.call_count, 1)
        self.assertIn("https://example.test/2.0/app-arm.dmg", text)
        self.assertIn("https://example.test/2.0/app-x64.dmg", text)
        self.assertIn(f'sha256_x86_64 = "{"d" * 64}"', text)

    def test_missing_regex_match_marks_app_failed(self) -> None:
        from unittest import mock

        entry = """id = "sample"
name = "Sample"
bundle_id = "com.example.sample"
install_path = "/Applications/Sample.app"
installer_type = "pkg"
expected_team_id = "TEAM123456"

[download_url]
universal = "https://example.test/App-1.0.pkg"

[version_source]
type = "regex"
url = "https://example.test/changelog"
pattern = "Version: ([0-9.]+)"
download_url_template = "https://example.test/App-{version}.pkg"
"""
        with tempfile.TemporaryDirectory() as tmp:
            catalog = Path(tmp)
            path = catalog / "sample.toml"
            path.write_text(entry)
            original = refresh.CATALOG
            refresh.CATALOG = catalog
            failed: set[str] = set()
            try:
                with mock.patch.object(refresh, "fetch", return_value="nothing here"):
                    changed = refresh.refresh_regex_downloads(failed)
            finally:
                refresh.CATALOG = original
            text = path.read_text()
        self.assertEqual(changed, 0)
        self.assertEqual(failed, {"sample"})
        self.assertIn("https://example.test/App-1.0.pkg", text)


if __name__ == "__main__":
    unittest.main()
