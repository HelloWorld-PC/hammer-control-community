#!/usr/bin/env python3
"""Finalize a 10-app catalog batch: hashes, verification stamp and cask map."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from installomator_coverage import parse_toml
from catalog_logos import set_top_level

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
CASKS = Path("/tmp/casks.json")
HOMEBREW_MAP = ROOT / "scripts" / "homebrew-casks.json"


def valid_sha256(value: object) -> bool:
    return (
        isinstance(value, str)
        and len(value) == 64
        and all(character in "0123456789abcdefABCDEF" for character in value)
    )


def cask_hash(cask: dict, url: str) -> str | None:
    if cask.get("url") == url and valid_sha256(cask.get("sha256")):
        return str(cask["sha256"])
    for variation in (cask.get("variations") or {}).values():
        if (
            isinstance(variation, dict)
            and variation.get("url") == url
            and valid_sha256(variation.get("sha256"))
        ):
            return str(variation["sha256"])
    return None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ids", required=True, help="comma-separated catalog ids")
    parser.add_argument("--date", default="2026-12-13")
    args = parser.parse_args(argv)

    ids = list(filter(None, args.ids.split(",")))
    casks = {cask["token"]: cask for cask in json.loads(CASKS.read_text())}
    mapping = json.loads(HOMEBREW_MAP.read_text())

    for app_id in ids:
        path = CATALOG / f"{app_id}.toml"
        data = parse_toml(path.read_text())
        source = (data.get("version_source") or {}).get("url", "")
        match = re.search(r"/cask/([^/]+)\.json$", source)
        token = match.group(1) if match else mapping.get(app_id)
        cask = casks.get(token or "")
        text = path.read_text()
        if cask:
            for architecture, url in (data.get("download_url") or {}).items():
                digest = cask_hash(cask, str(url))
                if digest:
                    text = set_top_level(text, f"sha256_{architecture}", digest)
            if app_id not in mapping:
                mapping[app_id] = token
        text = set_top_level(text, "last_verified_at", args.date)
        path.write_text(text)
        print(f"finalized {app_id}")

    HOMEBREW_MAP.write_text(json.dumps(dict(sorted(mapping.items())), indent=2) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
