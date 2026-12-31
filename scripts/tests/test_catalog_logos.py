"""Unit tests for the catalog logo pipeline."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import catalog_logos as logos  # noqa: E402


class InitialTests(unittest.TestCase):
    def test_multi_word_names_use_up_to_three_initials(self) -> None:
        self.assertEqual(logos.initials("Google Chrome"), "GC")
        self.assertEqual(logos.initials("Visual Studio Code"), "VSC")
        self.assertEqual(logos.initials("Microsoft Teams"), "MT")

    def test_single_word_names_use_two_characters(self) -> None:
        self.assertEqual(logos.initials("Slack"), "SL")
        self.assertEqual(logos.initials("1Password"), "1P")

    def test_runtime_overrides(self) -> None:
        self.assertIn("J21", logos.svg_for("java-21", "Java 21 (Temurin)"))
        self.assertIn("Py3", logos.svg_for("python-3.14", "Python 3.14"))

    def test_generated_tile_matches_catalog_padding(self) -> None:
        svg = logos.svg_for("slack", "Slack")
        self.assertIn('x="26" y="26" width="204" height="204" rx="46"', svg)


class AssetTests(unittest.TestCase):
    def test_colors_are_deterministic(self) -> None:
        self.assertEqual(logos.color_for("slack"), logos.color_for("slack"))
        self.assertIn(logos.color_for("slack"), logos.PALETTE)

    def test_generated_logo_is_256_square(self) -> None:
        logo = logos.LOGOS / "slack.png"
        self.assertTrue(logo.exists())
        self.assertEqual(logos.png_size(logo), (256, 256))

    def test_hash_matches_the_catalog(self) -> None:
        path = logos.CATALOG / "slack.toml"
        data = logos.parse_toml(path.read_text())
        self.assertEqual(data["logo_sha256"], logos.sha256(logos.LOGOS / "slack.png"))
        self.assertTrue(data["logo_url"].endswith("/slack.png"))

    def test_verify_passes_for_the_checked_in_set(self) -> None:
        self.assertEqual(logos.verify(logos.BASE_URL), 0)


if __name__ == "__main__":
    unittest.main()
