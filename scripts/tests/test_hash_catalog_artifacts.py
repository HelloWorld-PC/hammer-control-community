"""Unit tests for artifact digest pinning."""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

_SCRIPT = Path(__file__).resolve().parents[1] / "hash_catalog_artifacts.py"
_spec = importlib.util.spec_from_file_location("hash_catalog_artifacts", _SCRIPT)
assert _spec and _spec.loader
hashes = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(hashes)


class InsertHashesTests(unittest.TestCase):
    def test_replaces_an_existing_digest_without_duplicating_it(self) -> None:
        entry = """id = "app"
name = "App"
sha256_universal = "old"

[download_url]
universal = "https://example.test/App.dmg"
"""
        updated = hashes.insert_hashes(entry, {"universal": "new"})
        self.assertEqual(updated.count("sha256_universal"), 1)
        self.assertIn('sha256_universal = "new"', updated)
        self.assertNotIn('sha256_universal = "old"', updated)
        self.assertNotIn("\n\n\n", updated)

    def test_inserts_hashes_before_download_table(self) -> None:
        entry = """id = "app"
name = "App"

[download_url]
universal = "https://example.test/App.dmg"
"""
        updated = hashes.insert_hashes(entry, {"arm64": "a", "x86_64": "b"})
        self.assertIn('sha256_arm64 = "a"\nsha256_x86_64 = "b"', updated)
        self.assertLess(updated.index("sha256_arm64"), updated.index("[download_url]"))


if __name__ == "__main__":
    unittest.main()
