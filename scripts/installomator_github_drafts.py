#!/usr/bin/env python3
"""Generate catalog drafts for Installomator labels hosted on GitHub Releases.

Only labels whose download and version come from a GitHub repository are
handled. The bundle ID, Team ID and icon are verified afterwards by
``fetch_catalog_logos.py``. Labels that resolve to no unambiguous release
asset are reported and left for manual review.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

from installomator_coverage import (
    Label,
    load_labels_from_archive,
    load_labels_from_dir,
    parse_toml,
    slugify,
    toml_array,
    toml_string,
)

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
ARCH_TOKENS = {
    "arm64": ("arm64", "aarch64", "arm64"),
    "x86_64": ("x86_64", "x86-64", "x64", "amd64", "intel"),
}
INSTALLER_EXT = {
    "dmg": ".dmg",
    "pkg": ".pkg",
    "zip": ".zip",
}
SKIP_TOKENS = (
    "sha256",
    "checksum",
    "debug",
    "symbols",
    "symbol",
    "source",
    "src",
    "linux",
    "windows",
    "win64",
    "win32",
    "exe",
)


def github_repo(label: Label) -> tuple[str, str] | None:
    raw = label.raw
    match = re.search(
        r"(?:versionFromGit|downloadURLFromGit)\s+([A-Za-z0-9_.-]+)\s+([A-Za-z0-9_.-]+)",
        raw,
    )
    if match:
        return match.group(1), match.group(2)
    match = re.search(
        r"github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)(?:/|$)",
        raw,
    )
    if match:
        return match.group(1), match.group(2)
    return None


def github_json(url: str) -> dict:
    headers = {"User-Agent": "hammer-control-catalog/1.0", "Accept": "application/vnd.github+json"}
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=45) as response:
        return json.loads(response.read().decode("utf-8"))


def arch_of(name: str) -> str | None:
    lowered = name.lower()
    for arch, tokens in ARCH_TOKENS.items():
        if any(token in lowered for token in tokens):
            return arch
    return None


def choose_assets(assets: list[dict], installer_type: str, label_name: str) -> tuple[dict[str, dict], str | None]:
    extension = INSTALLER_EXT.get(installer_type)

    if not extension:
        return {}, f"unsupported installer type {installer_type}"

    candidates = []
    for asset in assets:
        name = str(asset.get("name") or "")
        lowered = name.lower()
        if not lowered.endswith(extension):
            continue
        if any(token in lowered for token in SKIP_TOKENS):
            continue
        if asset.get("size") and int(asset["size"]) == 0:
            continue
        candidates.append(asset)

    if not candidates:
        return {}, f"no {extension} asset"

    chosen: dict[str, dict] = {}
    universal = []
    for asset in candidates:
        name = str(asset["name"])
        arch = arch_of(name)
        if arch in ("arm64", "x86_64"):
            chosen.setdefault(arch, asset)
        else:
            universal.append(asset)

    if not chosen:
        # Prefer an asset whose name relates to the app; otherwise accept a
        # single universal asset.
        preferred = [
            asset
            for asset in universal
            if slugify(label_name).replace("-", "") in slugify(str(asset["name"])).replace("-", "")
        ]
        if len(preferred) == 1:
            chosen["universal"] = preferred[0]
        elif len(universal) == 1:
            chosen["universal"] = universal[0]
        else:
            return {}, "ambiguous assets: " + ", ".join(str(a["name"]) for a in universal[:5])

    if "arm64" not in chosen and "x86_64" not in chosen and "universal" in chosen:
        return chosen, None

    if "arm64" in chosen and "x86_64" in chosen:
        return {"arm64": chosen["arm64"], "x86_64": chosen["x86_64"]}, None

    if "universal" in chosen:
        return {"universal": chosen["universal"]}, None

    # A single architecture-specific asset is still usable for that arch.
    return chosen, None


def install_path_for(label: Label, name: str) -> str:
    app_name = label.app_name or name
    if app_name.endswith(".app"):
        return f"/Applications/{app_name}"
    return f"/Applications/{app_name}.app"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog-dir", type=Path, default=CATALOG)
    parser.add_argument("--drafts", type=Path, required=True)
    parser.add_argument("--labels-archive", type=Path)
    parser.add_argument("--labels-dir", type=Path)
    parser.add_argument("--only", type=Path, help="JSON file with a list of label names")
    parser.add_argument("--max-size-mb", type=int, default=250)
    args = parser.parse_args(argv)

    if args.labels_dir:
        labels = load_labels_from_dir(args.labels_dir)
    elif args.labels_archive:
        labels = load_labels_from_archive(args.labels_archive)
    else:
        raise SystemExit("--labels-dir or --labels-archive is required")

    only = set(json.loads(args.only.read_text())) if args.only else None
    existing = {path.stem for path in args.catalog_dir.glob("*.toml")}
    args.drafts.mkdir(parents=True, exist_ok=True)
    written: list[str] = []
    skipped: list[dict[str, str]] = []

    for label in sorted(labels.values(), key=lambda item: item.label):
        if only is not None and label.label not in only:
            continue
        repo = github_repo(label)
        if repo is None:
            continue
        app_id = slugify(label.label)
        if app_id in existing:
            continue
        owner, name = repo
        try:
            release = github_json(
                f"https://api.github.com/repos/{owner}/{name}/releases/latest"
            )
        except (urllib.error.URLError, json.JSONDecodeError) as error:
            skipped.append({"label": label.label, "reason": f"github: {error}"})
            continue
        tag = str(release.get("tag_name") or "")
        assets = [asset for asset in release.get("assets") or [] if isinstance(asset, dict)]
        installer_type = label.installer_type or "pkg"
        chosen, problem = choose_assets(assets, installer_type, label.name)
        if problem or not chosen:
            skipped.append({"label": label.label, "reason": problem or "no asset"})
            continue
        too_large = [
            str(asset["name"])
            for asset in chosen.values()
            if int(asset.get("size") or 0) > args.max_size_mb * 1024 * 1024
        ]
        if too_large:
            skipped.append({"label": label.label, "reason": "large asset " + ", ".join(too_large)})
            continue

        lines = [
            f"id = {toml_string(app_id)}",
            f"name = {toml_string(label.name)}",
            f"install_path = {toml_string(install_path_for(label, label.name))}",
            f"installer_type = {toml_string(installer_type)}",
            f"expected_team_id = {toml_string(label.team_id or '')}",
        ]
        if label.blocking_processes and label.blocking_processes != ["NONE"]:
            lines.append(f"blocking_processes = {toml_array(label.blocking_processes)}")
        lines.extend(["", "[download_url]"])
        for arch in ("universal", "arm64", "x86_64"):
            asset = chosen.get(arch)
            if asset:
                lines.append(f"{arch} = {toml_string(str(asset['browser_download_url']))}")
        lines.extend(
            [
                "",
                "[version_source]",
                'type = "vendor_json"',
                f"url = {toml_string(f'https://api.github.com/repos/{owner}/{name}/releases/latest')}",
                'json_pointer = "/tag_name"',
            ]
        )
        (args.drafts / f"{app_id}.toml").write_text("\n".join(lines) + "\n")
        written.append(app_id)

    print(json.dumps({"written": written, "skipped": skipped}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
