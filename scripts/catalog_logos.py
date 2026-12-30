#!/usr/bin/env python3
"""Generate and verify the per-app catalog logo tiles.

The checked-in tiles are the official app icons extracted from vendor
installers by ``scripts/fetch_catalog_logos.py``. This script generates an
original monogram only when no official icon is available, and keeps the
signed URL/hash fields in sync.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import struct
import subprocess
import sys
from pathlib import Path

from installomator_coverage import parse_toml

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog"
LOGOS = CATALOG / "logos"
BASE_URL = (
    "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/"
    "catalog/logos"
)
SIZE = 256
TILE_MARGIN = 26
TILE_SIZE = SIZE - TILE_MARGIN * 2
TILE_RADIUS = round(TILE_SIZE * 0.2237)
PALETTE = [
    "#0f172a",
    "#1e3a8a",
    "#3730a3",
    "#6d28d9",
    "#9d174d",
    "#b45309",
    "#047857",
    "#0f766e",
    "#0369a1",
    "#4338ca",
    "#7c2d12",
    "#334155",
]


INITIALS = {
    "java-8": "J8",
    "java-21": "J21",
    "java-25": "J25",
    "node-lts": "N",
    "python-3.14": "Py3",
    "python-3.15": "Py3",
}


def initials(name: str) -> str:
    words = re.findall(r"[A-Za-z0-9]+", name or "")
    if len(words) >= 2:
        return "".join(word[0] for word in words[:3]).upper()
    word = words[0] if words else "?"
    return word[:2].upper()


def color_for(app_id: str) -> str:
    digest = hashlib.sha256(app_id.encode("utf-8")).digest()
    return PALETTE[digest[0] % len(PALETTE)]


def font_size(text: str) -> int:
    return {1: 104, 2: 88, 3: 68}.get(len(text), 58)


def svg_for(app_id: str, name: str) -> str:
    text = INITIALS.get(app_id, initials(name))
    color = color_for(app_id)
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">
  <rect x="{TILE_MARGIN}" y="{TILE_MARGIN}" width="{TILE_SIZE}" height="{TILE_SIZE}" rx="{TILE_RADIUS}" fill="{color}"/>
  <text x="128" y="128" fill="#ffffff" font-family="SF Pro Display, Helvetica, Arial, sans-serif"
        font-size="{font_size(text)}" font-weight="700" text-anchor="middle"
        dominant-baseline="middle">{text}</text>
</svg>
"""


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def png_size(path: Path) -> tuple[int, int] | None:
    data = path.read_bytes()[:24]
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    return struct.unpack(">II", data[16:24])


def png_color_type(path: Path) -> int | None:
    data = path.read_bytes()[:29]
    if len(data) < 29 or data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    return data[25]


def set_top_level(text: str, key: str, value: str) -> str:
    lines = text.splitlines()
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    pattern = re.compile(rf'^(\s*{re.escape(key)}\s*=\s*").*("\s*)$')
    first_section = None
    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            first_section = index
            break
        match = pattern.match(line)
        if match:
            lines[index] = f"{match.group(1)}{escaped}{match.group(2)}"
            return "\n".join(lines) + "\n"
    new_line = f'{key} = "{escaped}"'
    if first_section is None:
        lines.append(new_line)
    else:
        lines.insert(first_section, new_line)
    return "\n".join(lines) + "\n"


def update_toml(path: Path, url: str, digest: str) -> None:
    text = path.read_text()
    text = set_top_level(text, "logo_url", url)
    text = set_top_level(text, "logo_sha256", digest)
    path.write_text(text)


def catalog_entries() -> list[tuple[Path, dict]]:
    entries = []
    for path in sorted(CATALOG.glob("*.toml")):
        entries.append((path, parse_toml(path.read_text())))
    return entries


def generate(force: bool, base_url: str) -> int:
    LOGOS.mkdir(parents=True, exist_ok=True)
    created = 0
    for path, data in catalog_entries():
        app_id = str(data["id"])
        target = LOGOS / f"{app_id}.png"
        if target.exists() and not force:
            continue
        svg = svg_for(app_id, str(data.get("name") or app_id))
        subprocess.run(
            [
                "rsvg-convert",
                "-w",
                str(SIZE),
                "-h",
                str(SIZE),
                "-o",
                str(target),
            ],
            input=svg.encode("utf-8"),
            check=True,
        )
        created += 1
        print(f"generated {target.relative_to(ROOT)}")
    update_hashes(base_url)
    print(f"generated {created} logo(s)")
    return 0


def update_hashes(base_url: str) -> int:
    updated = 0
    for path, data in catalog_entries():
        app_id = str(data["id"])
        logo = LOGOS / f"{app_id}.png"
        if not logo.exists():
            print(f"missing {logo.relative_to(ROOT)}", file=sys.stderr)
            continue
        width, height = png_size(logo) or (0, 0)
        if (width, height) != (SIZE, SIZE):
            print(
                f"{logo.relative_to(ROOT)} is {width}x{height}, expected {SIZE}x{SIZE}",
                file=sys.stderr,
            )
            continue
        update_toml(path, f"{base_url}/{app_id}.png", sha256(logo))
        updated += 1
    print(f"updated {updated} catalog entr{'y' if updated == 1 else 'ies'}")
    return 0


def verify(base_url: str) -> int:
    problems: list[str] = []
    for path, data in catalog_entries():
        app_id = str(data["id"])
        logo = LOGOS / f"{app_id}.png"
        if not logo.exists():
            problems.append(f"{app_id}: missing {logo.relative_to(ROOT)}")
            continue
        expected_url = f"{base_url}/{app_id}.png"
        if data.get("logo_url") != expected_url:
            problems.append(f"{app_id}: logo_url is not {expected_url}")
        if data.get("logo_sha256") != sha256(logo):
            problems.append(f"{app_id}: logo_sha256 does not match the file")
        if png_size(logo) != (SIZE, SIZE):
            problems.append(f"{app_id}: logo is not {SIZE}x{SIZE}")
        if png_color_type(logo) != 6:
            problems.append(f"{app_id}: logo is not an RGBA PNG")
    if problems:
        print("catalog logos: FAILED", file=sys.stderr)
        for problem in problems:
            print(f"- {problem}", file=sys.stderr)
        return 1
    print(f"catalog logos: OK ({len(catalog_entries())} entries)")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "command",
        choices=("generate", "update-hashes", "verify"),
        nargs="?",
        default="generate",
    )
    parser.add_argument("--force", action="store_true", help="overwrite existing tiles")
    parser.add_argument("--base-url", default=BASE_URL)
    args = parser.parse_args(argv)

    if args.command == "generate":
        return generate(args.force, args.base_url.rstrip("/"))
    if args.command == "update-hashes":
        return update_hashes(args.base_url.rstrip("/"))
    return verify(args.base_url.rstrip("/"))


if __name__ == "__main__":
    sys.exit(main())
