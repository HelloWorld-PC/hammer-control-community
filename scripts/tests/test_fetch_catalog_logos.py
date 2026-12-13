"""Unit tests for the official-logo fetch helpers."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import fetch_catalog_logos as fetch  # noqa: E402


class FindAppTests(unittest.TestCase):
    def test_prefers_the_catalog_install_path_name(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Helper.app").mkdir()
            (root / "Slack.app").mkdir()
            app = fetch.find_app(root, ["Slack.app"])
            self.assertEqual(app.name, "Slack.app")

    def test_skips_helper_and_updater_bundles(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Slack Helper.app").mkdir()
            (root / "Slack.app").mkdir()
            app = fetch.find_app(root, [])
            self.assertEqual(app.name, "Slack.app")

    def test_finds_a_nested_app(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            nested = root / "Payload" / "Applications"
            nested.mkdir(parents=True)
            (nested / "Nudge.app").mkdir()
            app = fetch.find_app(root, ["Nudge.app"])
            self.assertEqual(app.name, "Nudge.app")

    def test_returns_none_for_an_empty_tree(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(fetch.find_app(Path(tmp), ["Missing.app"]))


class NameTests(unittest.TestCase):
    def test_preferred_names_include_install_path_and_display_name(self) -> None:
        names = fetch.preferred_names(
            {"install_path": "/Applications/zoom.us.app", "name": "Zoom"}
        )
        self.assertEqual(names, ["zoom.us.app", "Zoom.app"])

    def test_preferred_names_ignore_a_non_app_install_path(self) -> None:
        names = fetch.preferred_names(
            {"install_path": "/Library/Java/JavaVirtualMachines/temurin-21.jdk", "name": "Java 21"}
        )
        self.assertEqual(names, ["Java 21.app"])


if __name__ == "__main__":
    unittest.main()
