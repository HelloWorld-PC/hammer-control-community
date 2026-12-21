"""Unit tests for the GitHub-releases Installomator draft generator."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import installomator_github_drafts as drafts  # noqa: E402
from installomator_coverage import parse_label_text  # noqa: E402


def label(raw: str, installer_type: str = "dmg") -> drafts.Label:
    return parse_label_text(
        f'sample)\n    name="Sample"\n    type="{installer_type}"\n{raw}\n    ;;',
        "sample",
    )


class GithubRepoTests(unittest.TestCase):
    def test_reads_version_from_git_and_download_url_from_git(self) -> None:
        self.assertEqual(
            drafts.github_repo(label("    appNewVersion=$(versionFromGit owner repo)")),
            ("owner", "repo"),
        )
        self.assertEqual(
            drafts.github_repo(label("    downloadURL=$(downloadURLFromGit org project)")),
            ("org", "project"),
        )

    def test_reads_a_github_release_url(self) -> None:
        self.assertEqual(
            drafts.github_repo(
                label('    downloadURL="https://github.com/example/app/releases/download/${appNewVersion}/App.dmg"')
            ),
            ("example", "app"),
        )

    def test_returns_none_for_vendor_urls(self) -> None:
        self.assertIsNone(drafts.github_repo(label('    downloadURL="https://vendor.example/app.dmg"')))


class AssetChoiceTests(unittest.TestCase):
    def test_picks_arm64_and_x86_64_assets(self) -> None:
        assets = [
            {"name": "App-1.0-arm64.dmg", "browser_download_url": "https://x/arm.dmg", "size": 10},
            {"name": "App-1.0-x64.dmg", "browser_download_url": "https://x/x64.dmg", "size": 10},
            {"name": "App-1.0-arm64.dmg.sha256", "browser_download_url": "https://x/arm.sha", "size": 1},
        ]
        chosen, problem = drafts.choose_assets(assets, "dmg", "App")
        self.assertIsNone(problem)
        self.assertEqual(set(chosen), {"arm64", "x86_64"})

    def test_accepts_a_single_universal_asset(self) -> None:
        assets = [
            {"name": "App-1.0-universal.dmg", "browser_download_url": "https://x/app.dmg", "size": 10},
        ]
        chosen, problem = drafts.choose_assets(assets, "dmg", "App")
        self.assertIsNone(problem)
        self.assertEqual(set(chosen), {"universal"})

    def test_reports_ambiguous_assets(self) -> None:
        assets = [
            {"name": "App-foo.dmg", "browser_download_url": "https://x/a.dmg", "size": 10},
            {"name": "App-bar.dmg", "browser_download_url": "https://x/b.dmg", "size": 10},
        ]
        _, problem = drafts.choose_assets(assets, "dmg", "App")
        self.assertIn("ambiguous", problem or "")

    def test_skips_non_installer_assets(self) -> None:
        assets = [
            {"name": "App-1.0.dmg", "browser_download_url": "https://x/app.dmg", "size": 10},
            {"name": "App-1.0-linux.tar.gz", "browser_download_url": "https://x/linux.tar.gz", "size": 10},
        ]
        chosen, problem = drafts.choose_assets(assets, "dmg", "App")
        self.assertIsNone(problem)
        self.assertEqual(chosen["universal"]["name"], "App-1.0.dmg")


if __name__ == "__main__":
    unittest.main()
