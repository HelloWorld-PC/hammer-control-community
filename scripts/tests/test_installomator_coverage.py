"""Unit tests for the Installomator coverage tool."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import installomator_coverage as coverage  # noqa: E402


LABEL = """
ghostty)
    name="ghostty"
    type="dmg"
    downloadURL="https://example.test/Ghostty.dmg"
    expectedTeamID="24VZTF6M5V"
    blockingProcesses=( "Ghostty" "ghostty-helper" )
    ;;
"""

DYNAMIC_LABEL = """
dynamic)
    name="Dynamic"
    type="pkg"
    downloadURL=$(curl -fsSL "https://example.test/latest")
    expectedTeamID="TEAM123456"
    ;;
"""


def cask(token: str, **overrides: object) -> dict:
    base = {
        "token": token,
        "version": "1.2.3",
        "url": "https://example.test/App.dmg",
        "artifacts": [
            {"app": ["App.app"], "target": "/Applications/App.app"},
        ],
        "variations": {},
    }
    base.update(overrides)
    return base


def catalog_entry(app_id: str, name: str, bundle_id: str, path: str) -> dict:
    return {
        "id": app_id,
        "name": name,
        "bundle_id": bundle_id,
        "install_path": path,
        "installer_type": "dmg",
    }


class ParseTests(unittest.TestCase):
    def test_parses_static_label_fields(self) -> None:
        label = coverage.parse_label_text(LABEL, "ghostty")
        self.assertIsNotNone(label)
        assert label is not None
        self.assertEqual(label.name, "ghostty")
        self.assertEqual(label.installer_type, "dmg")
        self.assertEqual(label.team_id, "24VZTF6M5V")
        self.assertEqual(label.blocking_processes, ["Ghostty", "ghostty-helper"])
        self.assertFalse(label.dynamic_url)

    def test_marks_a_dynamic_download_url(self) -> None:
        label = coverage.parse_label_text(DYNAMIC_LABEL, "dynamic")
        assert label is not None
        self.assertTrue(label.dynamic_url)
        self.assertIsNone(label.download_url)

    def test_parses_the_catalog_toml_subset(self) -> None:
        data = coverage.parse_toml(
            'id = "slack"\nname = "Slack"\ninstall_mode = "update_only"\n'
            'blocking_processes = ["Slack", "Slack Helper"]\n'
            '[download_url]\nuniversal = "https://example.test/Slack.pkg"\n'
        )
        self.assertEqual(data["id"], "slack")
        self.assertEqual(data["install_mode"], "update_only")
        self.assertEqual(data["blocking_processes"], ["Slack", "Slack Helper"])
        self.assertEqual(data["download_url"]["universal"], "https://example.test/Slack.pkg")


class MetadataTests(unittest.TestCase):
    def test_reads_a_single_quit_bundle_id(self) -> None:
        value, source = coverage.derive_bundle_id(
            cask("ghostty", artifacts=[{"uninstall": [{"quit": "com.example.ghostty"}]}]),
            "ghostty",
            coverage.parse_label_text(LABEL, "ghostty"),  # type: ignore[arg-type]
            {},
        )
        self.assertEqual(value, "com.example.ghostty")
        self.assertEqual(source, "cask_uninstall_quit")

    def test_picks_the_app_bundle_from_a_quit_list(self) -> None:
        value, _source = coverage.derive_bundle_id(
            cask(
                "discord",
                artifacts=[
                    {
                        "uninstall": [
                            {"quit": ["com.example.discord", "com.example.discord.helper"]}
                        ]
                    }
                ],
            ),
            "discord",
            coverage.parse_label_text(LABEL, "ghostty"),  # type: ignore[arg-type]
            {},
        )
        self.assertEqual(value, "com.example.discord")

    def test_refuses_an_updater_bundle_id(self) -> None:
        value, _source = coverage.derive_bundle_id(
            cask(
                "microsoft-teams",
                artifacts=[{"uninstall": [{"quit": "com.microsoft.autoupdate2"}]}],
            ),
            "microsoft-teams",
            coverage.parse_label_text(LABEL, "ghostty"),  # type: ignore[arg-type]
            {},
        )
        self.assertIsNone(value)

    def test_override_wins(self) -> None:
        value, source = coverage.derive_bundle_id(
            cask("warp"),
            "warp",
            coverage.parse_label_text(LABEL, "ghostty"),  # type: ignore[arg-type]
            {"bundle_ids": {"warp": "dev.warp.Warp-Stable"}},
        )
        self.assertEqual(value, "dev.warp.Warp-Stable")
        self.assertEqual(source, "override")

    def test_maps_arm_and_intel_variations(self) -> None:
        urls = coverage.download_urls_for(
            {
                "version": "1.20",
                "url": "https://example.test/App-arm64.dmg",
                "variations": {
                    "old": {"url": "https://example.test/App-x64-old.dmg", "version": "1.19"},
                    "current": {"url": "https://example.test/App-x64.dmg", "version": "1.20"},
                },
            },
            "dmg",
        )
        self.assertEqual(urls["arm64"], "https://example.test/App-arm64.dmg")
        self.assertEqual(urls["x86_64"], "https://example.test/App-x64.dmg")

    def test_does_not_mix_different_versions(self) -> None:
        urls = coverage.download_urls_for(
            {
                "version": "2.0",
                "url": "https://example.test/App-arm64.dmg",
                "variations": {
                    "old": {"url": "https://example.test/App-x64-old.dmg", "version": "1.0"},
                },
            },
            "dmg",
        )
        self.assertEqual(urls, {"arm64": "https://example.test/App-arm64.dmg"})

    def test_treats_an_unlabelled_url_as_universal(self) -> None:
        urls = coverage.download_urls_for(
            {"version": "1.0", "url": "https://example.test/App.dmg", "variations": {}},
            "dmg",
        )
        self.assertEqual(urls, {"universal": "https://example.test/App.dmg"})

    def test_corrects_a_zip_served_under_a_dmg_label(self) -> None:
        self.assertEqual(
            coverage.effective_installer_type(
                "https://example.test/App.zip", "dmg", "dmg"
            ),
            "zip",
        )
        self.assertEqual(
            coverage.effective_installer_type(
                "https://example.test/App.dmg", "pkgInDmg", "pkg_in_dmg"
            ),
            "pkg_in_dmg",
        )


class ClassificationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.labels = {
            "ghostty": coverage.parse_label_text(LABEL, "ghostty"),  # type: ignore[arg-type]
            "dynamic": coverage.parse_label_text(DYNAMIC_LABEL, "dynamic"),  # type: ignore[arg-type]
        }
        assert all(self.labels.values())
        self.casks = [cask("ghostty", artifacts=[{"uninstall": [{"quit": "com.example.ghostty"}]}])]
        self.by_token, self.by_app = coverage.build_cask_index(self.casks)
        self.catalog = {
            "existing": coverage.CatalogEntry(
                id="existing",
                name="Existing App",
                bundle_id="com.example.existing",
                install_path="/Applications/Existing App.app",
                installer_type="dmg",
                install_mode="install",
                managed_by=None,
                data={},
            )
        }

    def test_candidate_is_ready_when_metadata_is_complete(self) -> None:
        records = coverage.classify(
            self.labels,
            self.catalog,
            self.by_token,
            self.by_app,
            {"ghostty": 100},
            {},
        )
        record = next(item for item in records if item.label == "ghostty")
        self.assertEqual(record.status, "candidate")
        self.assertEqual(record.bundle_id, "com.example.ghostty")
        self.assertEqual(record.download_urls, {"universal": "https://example.test/App.dmg"})

    def test_alias_marks_an_app_as_covered(self) -> None:
        records = coverage.classify(
            self.labels,
            self.catalog,
            self.by_token,
            self.by_app,
            {},
            {"aliases": {"ghostty": "existing"}},
        )
        record = next(item for item in records if item.label == "ghostty")
        self.assertEqual(record.status, "covered")
        self.assertEqual(record.catalog_id, "existing")

    def test_bundle_id_marks_an_app_as_covered(self) -> None:
        self.catalog["existing"].bundle_id = "com.example.ghostty"
        records = coverage.classify(
            self.labels, self.catalog, self.by_token, self.by_app, {}, {}
        )
        record = next(item for item in records if item.label == "ghostty")
        self.assertEqual(record.status, "covered")

    def test_unknown_app_needs_metadata(self) -> None:
        records = coverage.classify(
            self.labels, self.catalog, self.by_token, self.by_app, {}, {}
        )
        dynamic = next(item for item in records if item.label == "dynamic")
        self.assertEqual(dynamic.status, "needs_metadata")

    def test_ignore_override_wins(self) -> None:
        records = coverage.classify(
            self.labels,
            self.catalog,
            self.by_token,
            self.by_app,
            {},
            {"ignore": {"ghostty": "not an app"}},
        )
        record = next(item for item in records if item.label == "ghostty")
        self.assertEqual(record.status, "ignored")

    def test_unsupported_installer_type_is_reported(self) -> None:
        label = coverage.parse_label_text(LABEL.replace('type="dmg"', 'type="bz2"'), "ghostty")
        records = coverage.classify(
            {"ghostty": label},  # type: ignore[dict-item]
            self.catalog,
            self.by_token,
            self.by_app,
            {},
            {},
        )
        record = next(item for item in records if item.label == "ghostty")
        self.assertEqual(record.status, "unsupported")


class DraftTests(unittest.TestCase):
    def setUp(self) -> None:
        label = coverage.parse_label_text(LABEL, "ghostty")
        assert label is not None
        self.record = coverage.AppRecord(
            label="ghostty",
            name="ghostty",
            app_key="ghostty",
            cask="ghostty",
            popularity=100,
            rank=1,
            status="candidate",
            catalog_id=None,
            bundle_id="com.example.ghostty",
            team_id="24VZTF6M5V",
            installer_type="dmg",
            download_urls={"universal": "https://example.test/Ghostty.dmg"},
            label_data=label,
        )
        self.cask = cask(
            "ghostty",
            artifacts=[
                {"uninstall": [{"quit": "com.example.ghostty"}]},
                {"app": ["Ghostty.app"], "target": "/Applications/Ghostty.app"},
            ],
        )

    def test_draft_contains_review_fields(self) -> None:
        text = coverage.draft_toml_with_cask(
            self.record, self.cask, "ghostty", {"name_overrides": {"ghostty": "Ghostty"}}
        )
        assert text is not None
        self.assertIn('name = "Ghostty"', text)
        self.assertIn('bundle_id = "com.example.ghostty"', text)
        self.assertIn('expected_team_id = "24VZTF6M5V"', text)
        self.assertIn('universal = "https://example.test/Ghostty.dmg"', text)
        self.assertIn('type = "vendor_json"', text)
        self.assertIn("Review the bundle ID", text)

    def test_draft_respects_update_only(self) -> None:
        text = coverage.draft_toml_with_cask(
            self.record, self.cask, "ghostty", {"update_only": ["ghostty"]}
        )
        assert text is not None
        self.assertIn('install_mode = "update_only"', text)

    def test_draft_refuses_existing_id(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            written = coverage.write_drafts(
                [self.record],
                {"ghostty": self.cask},
                {"ghostty": coverage.CatalogEntry("ghostty", "Ghostty", "com.example", "/Applications/Ghostty.app", "dmg", "install", None, {})},
                {},
                Path(tmp),
                10,
            )
            self.assertEqual(written, [])

    def test_draft_is_written_for_a_new_id(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            written = coverage.write_drafts(
                [self.record],
                {"ghostty": self.cask},
                {},
                {},
                Path(tmp),
                10,
            )
            self.assertEqual(len(written), 1)
            self.assertEqual(written[0].name, "ghostty.toml")
            parsed = coverage.parse_toml(written[0].read_text())
            self.assertEqual(parsed["id"], "ghostty")


class SummaryTests(unittest.TestCase):
    def test_reports_top_500_coverage(self) -> None:
        records = [
            coverage.AppRecord(
                label="covered",
                name="Covered",
                app_key="covered",
                cask="covered",
                popularity=100,
                rank=1,
                status="covered",
                catalog_id="covered",
                bundle_id="com.example.covered",
                team_id="TEAM123456",
                installer_type="dmg",
                download_urls={"universal": "https://example.test/covered.dmg"},
            ),
            coverage.AppRecord(
                label="missing",
                name="Missing",
                app_key="missing",
                cask="missing",
                popularity=50,
                rank=2,
                status="candidate",
                catalog_id=None,
                bundle_id="com.example.missing",
                team_id="TEAM123456",
                installer_type="dmg",
                download_urls={"universal": "https://example.test/missing.dmg"},
            ),
        ]
        summary = coverage.summarize(records, 2)
        self.assertEqual(summary["covered"], 1)
        self.assertEqual(summary["top_covered"], 1)
        self.assertEqual(summary["top_target"], 500)


if __name__ == "__main__":
    unittest.main()
